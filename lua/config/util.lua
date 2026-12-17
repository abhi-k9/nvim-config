-- Helpers shared by mappings, plugins and event handlers. The buffer
-- close paths all use the same order of operations. Check unsaved work,
-- switch affected windows to replacements, then delete hidden buffers.
-- A terminal close also ends the running job.

local M = {}

-- Join a relative path without collapsing a leading double slash on the base.
function M.join_relative(base, path)
  local last = base:sub(-1)
  local separated = last == "/" or (last == "\\" and vim.fn.has("win32") == 1)
  return base .. (separated and "" or "/") .. path
end

-- Treat only ~ and ~/ as home. Names like ~draft and $HOME are literal.
function M.expand_home(path)
  if path:sub(1, 1) ~= "~" then return path end
  local sep = path:sub(2, 2)
  if sep ~= "" and sep ~= "/" and not (sep == "\\" and vim.fn.has("win32") == 1) then
    return path
  end
  local home = vim.uv.os_homedir()
  if not home then return path end
  if sep == "" then return home end
  return M.join_relative(home, path:sub(3))
end

-- POSIX resolves a symlink before the following "..". Lexical normalization
-- alone could select a different file or invent a path through a missing
-- directory. Resolve only ambiguous parents, leaving the leaf for lstat.
-- Option directories have no leaf and may end in a doubled separator.
function M.literal_path(path, directory)
  if vim.fn.has("win32") == 0 and ("/" .. path .. "/"):find("/../", 1, true) then
    -- A trailing slash also rejects a regular file in a directory position.
    if directory then return vim.uv.fs_realpath(path .. "/") end
    local parent, leaf = path:match("^(.*)/([^/]+)$")
    if not parent or leaf == "." or leaf == ".." then return nil end
    local resolved, err = vim.uv.fs_realpath(parent .. "/")
    if not resolved then return nil, err end
    return M.join_relative(resolved, leaf)
  end
  return vim.fs.normalize(path, { plain = true })
end

-- Compare directory spellings, preserving distinct symlink aliases unless
-- ".." requires traversal. Two failed lookups never identify the same path.
function M.same_directory_path(root, cwd)
  if type(root) ~= "string" or root == "" or type(cwd) ~= "string" or cwd == "" then
    return false
  end
  local selected = M.literal_path(root, true)
  cwd = M.literal_path(cwd, true)
  if not selected or not cwd then return false end
  if vim.fn.has("win32") == 1 then
    cwd, selected = cwd:lower(), selected:lower()
  end
  return cwd == selected
end

-- Anchor configured paths before resolving parent components. A relative
-- launch file can have a different base from the editor's working directory.
function M.anchor_path(path, base)
  -- Do not expand $NAME, %, # or a literal POSIX backslash in real paths.
  local windows = vim.fn.has("win32") == 1
  if windows then path = path:gsub("\\", "/") end
  path = M.expand_home(path)
  if windows and path:match("^%a:") and not path:match("^%a:[/\\]") then
    error("Use a fully qualified Windows root; drive-relative paths are ambiguous: " .. path)
  end
  if windows and path:sub(1, 1) == "/" and path:sub(1, 2) ~= "//" then
    local drive = base:match("^%a:")
    assert(drive, "Use a fully qualified Windows root when the project is on a UNC share")
    path = drive .. path
  end
  local is_absolute = path:sub(1, 1) == "/"
    or windows and (path:match("^%a:[/\\]") or path:sub(1, 2) == "\\\\")
  return is_absolute and path or M.join_relative(base, path)
end

-- A configured path that cannot be resolved must never turn into a
-- plugin's default cwd. Pattern consumers only need anchor_path above.
function M.absolute_path(path, base, directory)
  path = M.anchor_path(path, base)
  local resolved, err = M.literal_path(path, directory)
  if not resolved then
    error(
      ("Cannot resolve %s %q: %s"):format(
        directory and "directory" or "file",
        path,
        err or "invalid path"
      )
    )
  end
  return resolved
end

-- Recheck both identity and in-place edits before removing recovery data.
function M.same_file_version(before, after)
  return before
    and after
    and before.type == "file"
    and after.type == "file"
    and before.dev == after.dev
    and before.ino == after.ino
    and before.size == after.size
    and before.mtime.sec == after.mtime.sec
    and before.mtime.nsec == after.mtime.nsec
end

-- Reject provider-owned URIs (diffview://, fugitive://, etc.). A file://
-- URI still names a file. The caller decides whether to include unnamed drafts.
local function file_buffer(buf, drafts)
  if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then return false end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then return drafts end
  return not name:match("^%a[%w+.-]+://") or name:match("^file://") ~= nil
end

-- Scope exposes the active tab through 'buflisted'. For another tab the
-- same flag answers the wrong question. Read that tab's membership once,
-- outside nvim_win_call (which temporarily changes the current tab).
local function replacement_group(cache, tab)
  local scope = cache.scope
  if not scope or tab == vim.api.nvim_get_current_tabpage() then return cache.live end
  if not cache.groups[tab] then
    local group = { buffers = scope.buffers(tab), members = {} }
    for _, buf in ipairs(group.buffers) do
      group.members[buf] = true
    end
    cache.groups[tab] = group
  end
  return cache.groups[tab]
end

-- Keep window-local alternates ahead of recency. Never read a file from
-- disk or redirect an editor split into a terminal, picker or other panel.
local function pick_replacement(win, excluded, cache, group)
  local function eligible(buf)
    if not buf or buf <= 0 or excluded[buf] or not vim.api.nvim_buf_is_loaded(buf) then
      return false
    end
    if group.members then
      if not group.members[buf] then return false end
    elseif vim.fn.buflisted(buf) == 0 then
      return false
    end
    return file_buffer(buf, true)
  end

  local alt = vim.api.nvim_win_call(win, function()
    return vim.fn.bufnr("#")
  end)
  if eligible(alt) then return alt end
  if group.best == false or eligible(group.best) then return group.best end

  -- One inventory for the whole batch. Rank each inactive tab over only
  -- its own members, and reuse the result until a hook invalidates it.
  if not cache.used then
    cache.used, cache.live.buffers = {}, {}
    local filter = { bufloaded = 1 }
    if not cache.background then filter.buflisted = 1 end
    for _, info in ipairs(vim.fn.getbufinfo(filter)) do
      cache.used[info.bufnr] = info.lastused
      if info.listed == 1 then table.insert(cache.live.buffers, info.bufnr) end
    end
  end
  local best, last
  -- Timestamps have second precision. Check newer buffer numbers first
  -- so a large batch of ties rarely needs more than one option lookup.
  for i = #group.buffers, 1, -1 do
    local buf = group.buffers[i]
    local used = cache.used[buf]
    if used and (not last or used > last or used == last and buf > best) and eligible(buf) then
      best, last = buf, used
    end
  end
  group.best = best or false
  return best
end

local function replace_in_window(win, buf, group)
  -- nvim_win_set_buf runs BufEnter in the target window without a tab
  -- switch. Scope can relist a background file there. Restore the live
  -- tab's flag afterwards, leaving genuinely shared files listed.
  local api = vim.api
  local active = api.nvim_get_current_tabpage()
  local private = group.members and not vim.bo[buf].buflisted
  local ok = pcall(api.nvim_win_set_buf, win, buf)
  if private and api.nvim_get_current_tabpage() == active and vim.fn.buflisted(buf) == 1 then
    vim.bo[buf].buflisted = false
  end
  return ok
end

local function detach_set_from_windows(excluded)
  local api = vim.api
  -- Scope is disabled at startup for sessions.global_buffers. Don't load
  -- an optional plugin just to close a file.
  local scope = package.loaded.scope
  local cache = { scope = scope, groups = {}, live = {} }
  local empty_by_tab = {}
  local function targeted(win)
    return api.nvim_win_is_valid(win) and excluded[api.nvim_win_get_buf(win)]
  end
  -- Most closes affect just the active tab. Include unlisted buffers
  -- in the MRU lookup only when a background tab needs a replacement.
  local targets = {}
  for _, win in ipairs(api.nvim_list_wins()) do
    if targeted(win) then
      targets[#targets + 1] = win
      if scope and api.nvim_win_get_tabpage(win) ~= api.nvim_get_current_tabpage() then
        cache.background = true
      end
    end
  end

  local function detach(win)
    if vim.wo[win].winfixbuf then
      -- A fixed window refuses even [No Name]. Keep the buffer if
      -- Neovim can't close the window (for example, the last one).
      pcall(api.nvim_win_close, win, false)
      return
    end
    local tab = api.nvim_win_get_tabpage(win)
    local group = replacement_group(cache, tab)
    local alt = pick_replacement(win, excluded, cache, group)
    if alt and replace_in_window(win, alt, group) then return end
    if not targeted(win) then return end

    -- :enew can reuse the target. Share a fresh blank among this
    -- tab's splits only, registering background blanks with Scope.
    local empty = empty_by_tab[tab]
    if not empty or not api.nvim_buf_is_valid(empty) then
      local ok, buf = pcall(api.nvim_create_buf, not group.members, false)
      if not ok then return end
      empty = buf
      empty_by_tab[tab] = empty
    end
    if targeted(win) and replace_in_window(win, empty, group) and group.members then
      scope.add(empty, tab)
    end
  end
  for _, win in ipairs(targets) do
    -- A replacement's hooks may close or repurpose other windows.
    if targeted(win) then detach(win) end
  end
end

local function delete_hidden_buffer(buf, force, name)
  -- A replacement hook can rename a target without marking it modified.
  if vim.api.nvim_buf_get_name(buf) ~= name then return false end
  -- An autocmd can reopen the target in any tab after the detach snapshot.
  -- Wiping it now would also close the newly opened window.
  if #vim.fn.win_findbuf(buf) > 0 then return false end
  -- Tree-sitter restores regex syntax via syntaxset on detach. Skip that
  -- work for a dying highlighter without affecting ordinary buffer deletes.
  local suppress = vim.b[buf].ts_highlight and vim.g.syntax_on == 1
  if suppress then vim.g.syntax_on = nil end
  local ok = pcall(vim.api.nvim_buf_delete, buf, { force = force })
  if suppress then vim.g.syntax_on = 1 end
  return ok
end

function M.delete_buffer_keep_windows(bufnr, force)
  if bufnr == 0 then bufnr = vim.api.nvim_get_current_buf() end
  if not vim.api.nvim_buf_is_valid(bufnr) then return "deleted" end
  force = force or vim.bo[bufnr].buftype == "terminal"
  if not force and vim.bo[bufnr].modified then return "skipped" end
  -- A wipe closes every window still showing this buffer.
  local name = vim.api.nvim_buf_get_name(bufnr)
  detach_set_from_windows({ [bufnr] = true })
  if not vim.api.nvim_buf_is_valid(bufnr) then return "deleted" end
  local ok = delete_hidden_buffer(bufnr, force, name)
  return ok and "deleted" or "failed"
end

-- Callers can pass any single-close result here. Success stays silent.
function M.notify_undeleted(bufnr, status)
  if status == "deleted" then return end
  local msg = status == "skipped"
      and "Kept open (unsaved changes): %s. Save the buffer before closing."
    or "Could not close: %s. Inspect :messages for the error."
  vim.notify(
    msg:format(vim.fn.fnamemodify(vim.api.nvim_buf_get_name(bufnr), ":t")),
    vim.log.levels.WARN
  )
end

-- A loop of single closes can make a window cycle through every selected
-- buffer, running fold and Git hooks on each switch. Collect the targets
-- first so each affected window needs at most one replacement.
-- Skip modified buffers and return counts and names for one summary.
function M.delete_buffers_keep_windows(bufs)
  local res = { deleted = 0, skipped = {}, failed = {} }
  local doomed, names = {}, {}
  local function shortname(b)
    local n = vim.fn.fnamemodify(names[b], ":t")
    return n ~= "" and n or ("[buf %d]"):format(b)
  end
  for _, target in ipairs(bufs) do
    local b = target == 0 and vim.api.nvim_get_current_buf() or target
    if b and vim.api.nvim_buf_is_valid(b) then
      names[b] = vim.api.nvim_buf_get_name(b)
      if vim.bo[b].modified then
        table.insert(res.skipped, shortname(b))
      else
        doomed[b] = true
      end
    end
  end
  detach_set_from_windows(doomed)
  for b in pairs(doomed) do
    -- Hooks fired while detaching may already have wiped another target.
    if not vim.api.nvim_buf_is_valid(b) then
      res.deleted = res.deleted + 1
    else
      -- Terminals need force to end the running job; modified targets have
      -- already been excluded above.
      local force = vim.bo[b].buftype == "terminal"
      if delete_hidden_buffer(b, force, names[b]) then
        res.deleted = res.deleted + 1
      else
        table.insert(res.failed, shortname(b))
      end
    end
  end
  return res
end

-- Name a few skipped or failed buffers without flooding the message area.
function M.notify_bulk_result(res)
  local parts = { ("Closed %d buffer(s)"):format(res.deleted) }
  local function name_list(t)
    local shown = vim.list_slice(t, 1, 3)
    local suffix = #t > 3 and (" (+%d more)"):format(#t - 3) or ""
    return table.concat(shown, ", ") .. suffix
  end
  if #res.skipped > 0 then
    table.insert(
      parts,
      ("skipped %d with unsaved changes: %s"):format(#res.skipped, name_list(res.skipped))
    )
  end
  if #res.failed > 0 then table.insert(parts, ("failed: %s"):format(name_list(res.failed))) end
  if #res.skipped > 0 then table.insert(parts, "save the remaining buffers before closing") end
  if #res.failed > 0 then table.insert(parts, "inspect :messages for errors") end
  local level = (#res.skipped + #res.failed) > 0 and vim.log.levels.WARN or vim.log.levels.INFO
  vim.notify(table.concat(parts, "; "), level)
end

-- Both pickers pass the selected buffers, or just the highlighted entry.
-- Give a specific reason for a single failure and summarize a batch.
-- The picker refreshes its entries after this call.
function M.delete_buffers_from_picker(bufs)
  local list = {}
  for _, b in ipairs(bufs) do
    if b then list[#list + 1] = b end
  end
  if #list > 1 then
    M.notify_bulk_result(M.delete_buffers_keep_windows(list))
  elseif list[1] and vim.api.nvim_buf_is_valid(list[1]) then
    M.notify_undeleted(list[1], M.delete_buffer_keep_windows(list[1]))
  end
end

-- Augroup with the config's "user_" prefix, cleared on (re)creation.
function M.augroup(name)
  return vim.api.nvim_create_augroup("user_" .. name, { clear = true })
end

-- Decode a stored comma-separated path option like copy_option_part().
-- Only a backslash before a comma is removed; Windows/UNC separators
-- remain literal. :set's own escaping has already happened at this point.
function M.option_paths(value)
  local entries, pos = {}, 1
  while pos <= #value do
    local chars = {}
    while pos <= #value and value:sub(pos, pos) ~= "," do
      if value:sub(pos, pos + 1) == "\\," then pos = pos + 1 end
      chars[#chars + 1] = value:sub(pos, pos)
      pos = pos + 1
    end
    entries[#entries + 1] = table.concat(chars)
    pos = pos + 1
    while value:sub(pos, pos) == " " do
      pos = pos + 1
    end
  end
  return entries
end

-- Keep the named-file predicate safe to pass directly to filters. Session
-- membership, fold views and winbars have no tooling size restriction here.
function M.is_file_buffer(buf)
  return file_buffer(buf, false)
end

-- LSP and format-on-save share this boundary. Write permissions and
-- formatter selection are separate decisions made by the save handler.
function M.is_tooling_buffer(buf)
  return file_buffer(buf, true) and not vim.b[buf].big_file
end

-- Mason extracts archives with tar. Some Windows installations find a
-- different tar first on PATH. It may reject --no-same-owner or interpret
-- the drive letter in a Windows path as a remote host.
--
-- Put a copy of System32's tar.exe in its own directory so other commands
-- such as find and sort keep their usual meaning. Only this editor and its
-- children inherit the change. Set vim.g.windows_tar_shim = false to opt out.
-- Tests can supply is_win, system_tar and dir via o. Return the directory
-- added to PATH, or nil when no change was needed.
function M.windows_tar_shim(o)
  o = o or {}
  local is_win = o.is_win
  if is_win == nil then is_win = vim.fn.has("win32") == 1 end
  if not is_win or vim.g.windows_tar_shim == false then return nil end
  local system_tar = o.system_tar
    or ((vim.env.SystemRoot or "C:\\Windows") .. "\\System32\\tar.exe")
  local src = vim.uv.fs_stat(system_tar)
  if not src then return nil end
  local function same(a, b)
    return vim.fs.normalize(a):lower() == vim.fs.normalize(b):lower()
  end
  local current = vim.fn.exepath("tar")
  if current ~= "" and same(current, system_tar) then return nil end
  local dir = o.dir or (vim.fn.stdpath("data") .. "/tar-shim")
  local shim = dir .. "/" .. vim.fs.basename(system_tar)
  -- Compare size and modification time to catch same-size updates.
  -- Reject links and publish a complete copy with one rename so a failed
  -- copy cannot put a truncated executable first on PATH.
  local dst = vim.uv.fs_lstat(shim)
  if not dst or dst.type ~= "file" or dst.size ~= src.size or dst.mtime.sec ~= src.mtime.sec then
    vim.fn.mkdir(dir, "p")
    -- Simultaneous editor starts must not rename or unlink each other's copy.
    local tmp = shim .. ".tmp-" .. vim.fn.getpid() .. "-" .. vim.uv.hrtime()
    local ok, err = vim.uv.fs_copyfile(system_tar, tmp)
    if ok then
      ok, err = vim.uv.fs_utime(tmp, src.atime.sec, src.mtime.sec)
    end
    if ok then
      if dst and dst.type ~= "file" then vim.uv.fs_unlink(shim) end
      ok, err = vim.uv.fs_rename(tmp, shim)
    end
    if not ok then
      vim.uv.fs_unlink(tmp)
      vim.notify(
        "tar shim: could not copy " .. system_tar .. ": " .. tostring(err),
        vim.log.levels.WARN
      )
      return nil
    end
  end
  local sep = is_win and ";" or ":"
  if not vim.startswith(vim.env.PATH or "", dir .. sep) then
    vim.env.PATH = dir .. sep .. (vim.env.PATH or "")
  end
  return dir
end

return M
