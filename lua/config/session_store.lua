-- Adapter for auto-session 02a5588. The backend opens the live script with
-- :mksession! before SessionWritePre. Even killing the editor in that event
-- can leave a zero-byte session. Keep the backend's naming and hook APIs,
-- but publish a completed script with one same-filesystem rename. Remove
-- this adapter once the pinned backend offers an atomic writer.
local M = {}
local script = require("config.session_script")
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

-- Preserve auto-session's optional companions. Each is independent of the
-- script, and none may be touched if the main write fails.
local function companions(session, path, name)
  if config.save_and_restore_shada then
    vim.cmd("wshada! " .. vim.fn.fnameescape(path .. ".shada"))
  end
  local lines = lib.flatten_table_and_split_strings(session.run_cmds("save_extra"))
  local data = config.save_extra_data and config.save_extra_data(name)
  if data then
    local literal = string.format("%q", data):gsub("\\\n", "\\n")
    lines[#lines + 1] = "lua require('auto-session').restore_extra_data(" .. literal .. ")"
  end
  -- Post-save callbacks can create a colliding session too.
  local extra, existing = script.companion(path)
  if #lines > 0 then
    assert(vim.fn.writefile(lines, extra) == 0, "Cannot write " .. extra)
  elseif existing then
    assert(vim.uv.fs_unlink(extra))
  end
end

local function save(session, requested, opts)
  local dir = lib.validate_root_dir(session.get_root_dir())
  local name, manual = names(session, requested)
  local filename = lib.escape_session_name(name) .. ".vim"
  local path = dir .. filename
  script.check_destination(path)
  lib.close_ignored_filetypes(config.close_filetypes_on_save)
  local results = session.run_cmds("pre_save", name) or {}
  if opts.is_autosave and vim.tbl_contains(results, false) then return false end
  script.publish(dir, path)
  session.manually_named_session = manual or config.single_session_mode
  local ok, err = pcall(function()
    -- Diffview and other listeners derive companion paths from v:this_session.
    -- Only notify them after the final path has been published.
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
function M.save(session, name, opts, recover)
  -- Do not let a hook re-enter the same save and clobber its pending layout.
  if saving then return false end
  saving = true
  local ok, result = pcall(save, session, name, opts or {})
  -- A late veto, a failed publish or a failed companion bypasses post_save.
  -- Unwind only the panel snapshot, with the reentrancy guard still held.
  if recover and (not ok or not result) then
    local restored, err = pcall(recover)
    if not restored then vim.notify(tostring(err), vim.log.levels.WARN) end
  end
  saving = false
  if ok then return result end
  vim.notify("Session save failed: " .. tostring(result), vim.log.levels.ERROR)
  return false
end

-- The pinned delete_session_file removes companions even when delete()
-- returns -1. Keep backend name resolution (including legacy sessions)
-- and picker selection, replacing only the shared file operation.
function M.delete(session, path, name)
  session.run_cmds("pre_delete", name)
  local ok, deleted = pcall(script.delete, path)
  if not ok or not deleted then
    vim.notify(
      "Session delete failed: " .. (ok and path or tostring(deleted)),
      vim.log.levels.ERROR
    )
    return false
  end
  if
    vim.v.this_session ~= ""
    and vim.fs.normalize(vim.v.this_session, { plain = true })
      == vim.fs.normalize(path, { plain = true })
  then
    vim.v.this_session = ""
    if config.auto_save then session.disable_auto_save() end
  end
  session.run_cmds("post_delete", name)
  vim.notify("Session deleted: " .. (name or path))
  return true
end

function M.restore(original, path, opts)
  -- Validate before the backend closes any windows. A truncated prefix can
  -- be valid Vimscript and silently replace the layout with a blank tab.
  local ok, err = pcall(script.check_restore, path)
  if not ok then
    vim.notify(
      "Session restore cancelled, keeping the current layout. " .. tostring(err),
      vim.log.levels.ERROR
    )
    return false
  end
  return original(path, opts)
end

return M
