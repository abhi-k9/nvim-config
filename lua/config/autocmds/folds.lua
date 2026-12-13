-- lua/config/autocmds/folds.lua
--
-- Fold persistence via view files (:mkview / :loadview) and the view-file
-- janitor.

local util = require("config.util")
local augroup = util.augroup
local settings = require("config.settings")

-- ---------------------------------------------------------------------------
-- Fold persistence — remember which folds you had open/closed, per file,
-- across restarts. Uses native view files (:mkview / :loadview); see the
-- viewoptions note in lua/config/options.lua for why this is decoupled from
-- both the session system and nvim-ufo.
--
-- The one wrinkle is timing: ufo recomputes folds ASYNCHRONOUSLY when a buffer
-- loads (LSP-backed) and would reopen them. Rather than hook ufo — it exposes
-- no "folds applied" event, and coupling to its internals is exactly what we're
-- avoiding — we restore on entry and reassert once on the first
-- CursorHold after entering. CursorHold fires after `updatetime` (250ms) of
-- idle. This usually follows ufo's initial work, but does not wait for an
-- arbitrarily slow provider. The same native restore also works without ufo.
-- NOTE: viewoptions is
-- folds-only, but that alone does NOT hold the cursor still — :loadview can
-- still shift it as a side effect of its fold-restore commands (the zE +
-- fold-recreation motions leave the cursor wherever they finish, and with no
-- `cursor` entry in the view there is nothing to put it back). Because the
-- reassert fires ~updatetime after entry — often just after a gd / <C-o> /
-- <C-i> jump has settled — an unguarded loadview yanks the cursor off the
-- jump target a beat later. So BOTH loadview calls below wrap it in
-- winsaveview()/winrestview(): the folds are applied, the cursor/scroll are
-- put back exactly where they were.
-- ---------------------------------------------------------------------------
local fold_persistence = augroup("fold_persistence")

-- Only real, named file buffers get a persisted view. buftype ~= "" excludes
-- terminals, help, quickfix, neo-tree, dap panels, etc.; the skip-list covers
-- filetypes where a remembered fold state is unwanted (commit messages).
local FOLD_VIEW_SKIP_FT = { gitcommit = true, gitrebase = true, hgcommit = true, help = true }
-- URI-named buffers (diffview://, fugitive://, …) are excluded even though
-- some have buftype "": their names aren't files, and loadview on one
-- failed with "E484: Can't open file …/view//diffview:=+…".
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

-- Load the saved folds unless there is no view yet (loadview would leave
-- E484 in v:errmsg) or the file changed on disk after the view was
-- written (e.g. `git checkout`): stale manual fold ranges would land on
-- the wrong lines.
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
  -- Apply only the folds; loadview can otherwise move the cursor (see the
  -- header note), so bracket it with a view save/restore.
  local view = vim.fn.winsaveview()
  local loaded = pcall(vim.cmd, "silent loadview")
  pcall(vim.fn.winrestview, view)
  return loaded
end

-- Save fold state when leaving a window or after writing. Use pcall so an
-- odd buffer can never raise (e.g. a name that can't be encoded to a viewfile).
--
-- The view is saved IN a real window that shows the buffer
-- (nvim_win_call), found across all tabs. Two cases need this:
--   * Quitting: `:qa` fires BufWinLeave for every window while some OTHER
--     buffer is current, so "save only if the buffer is current" would
--     keep just one window's folds.
--   * `:wa`: background buffers are written from the temporary autocmd
--     window, which is a float; mkview there would record the autocmd
--     window's state. Floats are never used as the source.
vim.api.nvim_create_autocmd({ "BufWinLeave", "BufWritePost" }, {
  group = fold_persistence,
  callback = function(args)
    if not fold_view_eligible(args.buf) then return end
    -- Prefer the current window; otherwise the first NON-floating window
    -- showing the buffer in ANY tab (win_findbuf — bufwinid() only looks
    -- at the current tab, and while quitting the buffer's window is
    -- usually in another one).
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
      -- Fires ~updatetime after a gd / <C-o> / <C-i> jump settles, hence the
      -- cursor-preserving load.
      load_fold_view(args.buf)
    end
  end,
})

-- ---------------------------------------------------------------------------
-- View-file janitor. mkview above creates one file per edited buffer and
-- Neovim never deletes them, so 'viewdir' would grow without bound (a few
-- KB per file, but thousands of files after a year — and stale views for
-- long-gone projects). On the first eligible exit each day, prune views older than
-- retention.views_days (90 by default; false disables cleanup):
-- loadview refreshes a file's mtime implicitly via the following mkview
-- on leave, so anything 90 days cold belongs to files you no longer
-- open. Failed removals are ignored; the scan is flat and excludes unrelated
-- filenames and directories.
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
