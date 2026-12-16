-- Persist folds per file with :mkview and :loadview. Sessions save the
-- window layout separately. The restore path also works without nvim-ufo.
--
-- UFO can finish computing folds after the buffer appears. Restore on
-- entry and try once more at the first CursorHold if the text and saved
-- view still match. A slow provider can finish after that retry.

local util = require("config.util")
local augroup = util.augroup
local settings = require("config.settings")

local fold_persistence = augroup("fold_persistence")

-- Commit and rebase buffers should always open with a fresh view.
local FOLD_VIEW_SKIP_FT = { gitcommit = true, gitrebase = true, hgcommit = true, help = true }
-- is_file_buffer also excludes virtual panes such as diffview:// buffers,
-- which can have an empty buftype just like ordinary files.
local function fold_view_eligible(buf)
  -- Manual ranges in the view belong to the saved text. Never load
  -- them onto unsaved edits or replace them with ranges we may discard.
  return not vim.b[buf].big_file
    and not vim.bo[buf].modified
    and util.is_file_buffer(buf)
    and not FOLD_VIEW_SKIP_FT[vim.bo[buf].filetype]
end

-- The file :mkview writes for `buf` (Neovim's get_view_file()): the
-- home-relative path with "=" doubled and every path separator turned
-- into "=+" (on Windows ":" into "=-"), plus a trailing "=".
local function view_file(buf)
  local win = vim.fn.has("win32") == 1
  local name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":p:~")
  name = name:gsub("[=/\\:]", function(c)
    if c == "=" then return "==" end
    if c == "/" or (win and c == "\\") then return "=+" end
    if win and c == ":" then return "=-" end
  end)
  return vim.fs.joinpath(vim.o.viewdir, name .. "=")
end

-- An external edit or branch switch can invalidate the saved line ranges.
-- Leave folds alone if the source is newer than the view.
local function load_fold_view(buf)
  local saved = vim.uv.fs_stat(view_file(buf))
  -- First visits have nothing to restore. Avoid probing the source file
  -- (which may be on a network share) until a saved view actually exists.
  if not saved then return end
  local source = vim.uv.fs_stat(vim.api.nvim_buf_get_name(buf))
  if not source then return end
  -- getftime() loses subsecond precision: a rapid external rewrite in
  -- the same second can otherwise replay fold ranges from old contents.
  if
    source.mtime.sec > saved.mtime.sec
    or (source.mtime.sec == saved.mtime.sec and source.mtime.nsec > saved.mtime.nsec)
  then
    return
  end
  -- Fold commands move the cursor even when viewoptions saves only folds.
  -- Preserve the current scroll position and any jump made before the retry.
  local view = vim.fn.winsaveview()
  local loaded = pcall(vim.cmd, "silent loadview")
  pcall(vim.fn.winrestview, view)
  return loaded
end

-- Save from a real window displaying the file. During :qa the current
-- window may show another file. During :wa Neovim can run the write in a
-- temporary floating window whose folds do not reflect the user's view.
vim.api.nvim_create_autocmd({ "BufWinLeave", "BufWritePost" }, {
  group = fold_persistence,
  callback = function(args)
    if not fold_view_eligible(args.buf) then return end
    -- win_findbuf can locate a window in another tab during shutdown.
    local win = vim.api.nvim_get_current_win()
    if
      vim.api.nvim_win_get_buf(win) ~= args.buf
      or vim.api.nvim_win_get_config(win).relative ~= ""
    then
      win = nil
      for _, w in ipairs(vim.fn.win_findbuf(args.buf)) do
        if vim.api.nvim_win_get_config(w).relative == "" then
          win = w
          break
        end
      end
    end
    if not win then return end
    pcall(vim.api.nvim_win_call, win, function()
      vim.cmd("silent mkview")
      -- All splits share this file. An older entry must not reassert the
      -- layout just saved by a different window.
      vim.b[args.buf].fold_view_revision = (vim.b[args.buf].fold_view_revision or 0) + 1
    end)
  end,
})

local function restore_fold_view(buf)
  vim.w.fold_view_pending = nil
  if fold_view_eligible(buf) and load_fold_view(buf) then
    vim.w.fold_view_pending = {
      buf = buf,
      revision = vim.b[buf].fold_view_revision or 0,
      tick = vim.api.nvim_buf_get_changedtick(buf),
    }
  end
end

vim.api.nvim_create_autocmd("BufWinEnter", {
  group = fold_persistence,
  callback = function(args)
    restore_fold_view(args.buf)
  end,
})

-- A session can split a window without another BufWinEnter for the same
-- file. :doautoall sends SessionLoadPost per buffer, sometimes from a
-- temporary window. Initialize only the missing views in the final layout.
vim.api.nvim_create_autocmd("SessionLoadPost", {
  group = fold_persistence,
  callback = function(args)
    local buf = args.buf
    if not fold_view_eligible(buf) then return end
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      local pending = vim.w[win].fold_view_pending
      if
        (not pending or pending.buf ~= buf) and vim.api.nvim_win_get_config(win).relative == ""
      then
        vim.api.nvim_win_call(win, function()
          restore_fold_view(buf)
        end)
      end
    end
  end,
})

-- Give ufo one idle interval to apply its folds. Consume the pending restore
-- even on a mismatch. Edits (including undo), a different buffer or a newer
-- saved view invalidate the ranges captured on entry.
vim.api.nvim_create_autocmd("CursorHold", {
  group = fold_persistence,
  callback = function(args)
    local pending = vim.w.fold_view_pending
    if not pending then return end
    vim.w.fold_view_pending = nil
    if
      pending.buf == args.buf
      and pending.tick == vim.api.nvim_buf_get_changedtick(args.buf)
      and pending.revision == (vim.b[args.buf].fold_view_revision or 0)
      and fold_view_eligible(args.buf)
    then
      load_fold_view(args.buf)
    end
  end,
})

-- ---------------------------------------------------------------------------
-- Prune old views on exit. Saving a view refreshes its modification time.
-- retention.views_days defaults to 90 days. Set it to false to disable
-- cleanup. Only files with a native view name are eligible.
-- ---------------------------------------------------------------------------
local DAY = 86400

-- Use an exclusive, dated marker so editors exiting together share one scan.
-- Yesterday's timestamp also covers the part of a 24-hour interval that
-- crosses midnight. Keep markers outside the user's configurable viewdir.
local function claim_view_scan(dir, now)
  local real = vim.uv.fs_realpath(dir)
  if not real then return end
  local state = vim.fs.joinpath(vim.fn.stdpath("state"), "fold-view-cleanup", vim.fn.sha256(real))
  local today = os.date("!%Y-%m-%d", now)
  local marker = state .. "/" .. today
  if vim.uv.fs_lstat(marker) then return end
  local yesterday = vim.uv.fs_lstat(state .. "/" .. os.date("!%Y-%m-%d", now - DAY))
  if yesterday and now - yesterday.mtime.sec < DAY then return end

  -- mkdir("p") can race with another editor creating the same parents.
  -- The exclusive open decides which editor owns today's cleanup.
  pcall(vim.fn.mkdir, state, "p", 448)
  local fd = vim.uv.fs_open(marker, "wx", 384)
  if not fd then return end
  vim.uv.fs_close(fd)
  -- An exit suspended across midnight can win yesterday's marker after
  -- another editor has already checked it and started today's scan.
  if os.date("!%Y-%m-%d", os.time()) ~= today then
    vim.uv.fs_unlink(marker)
    return
  end
  return marker, state, today
end

-- Never unlink a public view name after checking it. A concurrent :mkview
-- may have replaced it in the meantime. Move the candidate aside on the
-- same filesystem, then verify the actual file we acquired. A hard link
-- restores a racing replacement only if no newer view occupies its name.
local function retire_view(path, before, parked)
  local uv = vim.uv
  if not util.same_file_version(before, uv.fs_lstat(path)) then return end
  if not uv.fs_rename(path, parked) then return end
  if util.same_file_version(before, uv.fs_lstat(parked)) or uv.fs_link(parked, path) then
    uv.fs_unlink(parked)
  else
    vim.notify("View changed during cleanup. Kept a copy at " .. parked, vim.log.levels.WARN)
  end
end

vim.api.nvim_create_autocmd("VimLeavePre", {
  group = augroup("view_janitor"),
  callback = function()
    local days = settings.limit("retention.views_days", 90)
    if days == false then return end
    -- Keep drive roots and literal POSIX backslashes intact.
    local dir = vim.o.viewdir
    local now = os.time()
    local marker, state, today = claim_view_scan(dir, now)
    if not marker then return end
    local handle = vim.uv.fs_scandir(dir)
    if not handle then
      vim.uv.fs_unlink(marker) -- let the next exit retry
      return
    end
    local staging
    local cutoff = now - days * DAY
    while true do
      local name, t = vim.uv.fs_scandir_next(handle)
      if not name then break end
      -- This directory is configurable and may contain unrelated files.
      -- Native view names encode a path separator as =+ and finish with
      -- = (the default view) or =[1-9].vim (a numbered view).
      if
        t == "file"
        and name:find("=+", 1, true)
        and (name:sub(-1) == "=" or name:match("=[1-9]%.vim$"))
      then
        local path = util.join_relative(dir, name)
        local st = vim.uv.fs_stat(path)
        if st and st.type == "file" and st.mtime.sec < cutoff then
          if staging == nil then
            staging = vim.uv.fs_mkdtemp(util.join_relative(dir, ".view-cleanup-XXXXXX")) or false
          end
          if staging then retire_view(path, st, util.join_relative(staging, name)) end
        end
      end
    end
    -- Only an empty staging directory is disposable.
    if staging then vim.uv.fs_rmdir(staging) end
    -- Retire older markers after a successful scan, even if Neovim was
    -- closed for several days. A newer editor may already own a later date.
    for name, kind in vim.fs.dir(state, { plain = true }) do
      if kind == "file" and name < today and name:match("^%d%d%d%d%-%d%d%-%d%d$") then
        vim.uv.fs_unlink(state .. "/" .. name)
      end
    end
  end,
})
