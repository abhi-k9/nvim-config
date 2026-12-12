-- Adapter for auto-session 02a5588. The backend opens the live script with
-- :mksession! before SessionWritePre. Even killing the editor in that event
-- can leave a zero-byte session. Keep the backend's naming and hook APIs,
-- but publish a completed script with one same-filesystem rename. Remove
-- this adapter once the pinned backend offers an atomic writer.
local M = {}
local uv = vim.uv
local lib = require("auto-session.lib")
local config = require("auto-session.config")

local function names(session, name)
  local cwd = vim.fn.getcwd(-1, -1)
  if config.resolve_symlinks then cwd = lib.remove_trailing_separator(vim.fn.resolve(cwd)) end
  local branch = config.git_use_branch_name
      and lib.get_git_branch_name(nil, config.git_use_branch_name)
    or nil
  local tag = config.custom_session_tag and config.custom_session_tag(cwd) or nil
  local default = lib.combine_session_name_with_git_and_tag(cwd, branch, tag)
  if not name or name == "" then
    name = default
    if session.manually_named_session and vim.v.this_session ~= "" then
      name = lib.escaped_session_path_to_session_name(vim.v.this_session)
    end
  end
  return name, name ~= default
end

local function publish(dir, path)
  local old, err, code = uv.fs_lstat(path)
  if not old and code ~= "ENOENT" then error(err) end
  if old and (old.type ~= "file" or vim.fn.filewritable(path) ~= 1) then
    error("Cannot replace non-regular or read-only session: " .. path)
  end
  -- A private directory keeps the staged script out of the session picker
  -- and prevents two editor processes from sharing a temporary filename.
  local stage = assert(uv.fs_mkdtemp(dir .. ".save-XXXXXX"))
  local file = vim.fs.joinpath(stage, "session.vim")
  local previous = vim.v.this_session
  local ok, failure = pcall(function()
    -- Native SessionWritePost listeners (including Diffview) derive companion
    -- paths from v:this_session. Deliver it only after publication.
    vim.api.nvim_exec_autocmds("SessionWritePre", { modeline = false })
    vim.cmd("noautocmd mksession! " .. vim.fn.fnameescape(file))
    vim.v.this_session = previous
    -- Neovim 0.13 closes each generated script with this command. A
    -- nonempty prefix alone is not proof of a complete write.
    local tail = vim.fn.readfile(file, "", -4)
    assert(vim.tbl_contains(tail, "unlet SessionLoad"), "Incomplete session script")
    if old and vim.fn.has("win32") == 0 then assert(uv.fs_chmod(file, old.mode % 512)) end
    assert(uv.fs_rename(file, path))
  end)
  if not ok then
    vim.v.this_session = previous
    uv.fs_unlink(file)
  end
  uv.fs_rmdir(stage)
  if not ok then error(failure) end
  vim.v.this_session = path
end

-- Preserve auto-session's optional companions. Each is independent of the
-- script, and none may be touched if the main write fails.
local function companions(session, path, name)
  if config.save_and_restore_shada then
    vim.cmd("wshada! " .. vim.fn.fnameescape(path .. ".shada"))
  end
  local extra = path:gsub("%.vim$", "x.vim")
  local lines = lib.flatten_table_and_split_strings(session.run_cmds("save_extra"))
  local data = config.save_extra_data and config.save_extra_data(name)
  if data then
    local literal = string.format("%q", data):gsub("\\\n", "\\n")
    lines[#lines + 1] = "lua require('auto-session').restore_extra_data(" .. literal .. ")"
  end
  -- A distinct named session (e.g. projectx) may share this suffix.
  if uv.fs_stat(extra) and lib.is_session_file(extra) then
    if #lines > 0 then error("Session companion is another session: " .. extra) end
  elseif #lines > 0 then
    assert(vim.fn.writefile(lines, extra) == 0, "Cannot write " .. extra)
  elseif uv.fs_stat(extra) then
    assert(uv.fs_unlink(extra))
  end
end

local function save(session, requested, opts)
  local dir = lib.validate_root_dir(session.get_root_dir())
  local name, manual = names(session, requested)
  local filename = lib.escape_session_name(name) .. ".vim"
  local path = dir .. filename
  lib.close_ignored_filetypes(config.close_filetypes_on_save)
  local results = session.run_cmds("pre_save", name) or {}
  if opts.is_autosave and vim.tbl_contains(results, false) then return false end
  vim.cmd("%argdelete")
  publish(dir, path)
  session.manually_named_session = manual or config.single_session_mode
  local ok, err = pcall(function()
    vim.api.nvim_exec_autocmds("SessionWritePost", { modeline = false })
    companions(session, path, name)
    session.run_cmds("post_save", name)
  end)
  if not ok then
    vim.notify(
      "Session script saved, but follow-up failed: " .. tostring(err),
      vim.log.levels.ERROR
    )
    return false
  end
  if opts.show_message ~= false then
    vim.notify("Saved session: " .. lib.get_session_display_name(filename))
  end
  return true
end

local saving = false
function M.save(session, name, opts)
  -- Do not let a hook re-enter the same save and clobber its pending layout.
  if saving then return false end
  saving = true
  local ok, result = pcall(save, session, name, opts or {})
  saving = false
  if ok then return result end
  vim.notify("Session save failed: " .. tostring(result), vim.log.levels.ERROR)
  return false
end

function M.restore(original, path, opts)
  -- Older interrupted writes may have left an empty script. Sourcing it
  -- succeeds after the backend has already closed the current layout.
  local stat = uv.fs_stat(path)
  if stat and stat.size == 0 then
    vim.notify("Empty session file, keeping the current layout: " .. path, vim.log.levels.ERROR)
    return false
  end
  return original(path, opts)
end

return M
