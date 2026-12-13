-- The fork's atomic writer protects the primary script. The host also needs
-- a shared lock, generation checks and SessionWritePost inside VimLeavePre.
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

local saving

-- Diffview+ can register either save itself or a closure that also updates
-- its restore generation. Keep each handler intact and guard the whole call.
-- Only the writer that published the managed script may update its review.
local function save_review(callback, ev)
  local path = vim.v.this_session
  if ev.event == "SessionWritePost" and saving and saving.version then
    if path == saving.path then
      script.if_current(path, saving.version, function()
        callback(ev)
      end)
    end
    return
  end
  if ev.event == "VimLeave" and path ~= "" then
    -- We emit SessionWritePost even at shutdown. The fallback has no
    -- generation to check and could resurrect a deleted review.
    local root = vim.fs.normalize(vim.fn.fnamemodify(config.root_dir, ":p"), { plain = true })
    if vim.fs.dirname(path) == root then return end
  end
  return callback(ev) -- Native :mksession outside the adapter.
end

function M.guard_diffview()
  local api = vim.api
  local group = "diffview_session"
  if vim.fn.exists("#" .. group) == 0 then return end
  local desc = "Guard Diffview session ownership"
  local events = { "VimLeave", "SessionWritePost" }
  for _, cmd in ipairs(api.nvim_get_autocmds({ group = group, event = events })) do
    local callback = cmd.callback
    if type(callback) == "function" and cmd.desc ~= desc then
      api.nvim_del_autocmd(cmd.id)
      api.nvim_create_autocmd(cmd.event, {
        group = group,
        desc = desc,
        pattern = cmd.pattern,
        once = cmd.once,
        callback = function(ev)
          return save_review(callback, ev)
        end,
      })
    end
  end
end

-- The fork reports hook errors after running the entire list. Stop at the
-- first exception so later hooks cannot act on a half-prepared layout.
local function collect(cmds, name)
  local results = {}
  for _, cmd in ipairs(cmds or {}) do
    if type(cmd) == "function" then
      results[#results + 1] = cmd(name)
    else
      results[#results + 1] = vim.cmd(cmd)
    end
  end
  return results
end

-- Preserve auto-session's optional companions. Each is independent of the
-- script, and none may be touched if the main write fails.
local function companions(path, name, version)
  if config.save_and_restore_shada then
    script.if_current(path, version, function()
      vim.cmd("wshada! " .. vim.fn.fnameescape(path .. ".shada"))
    end)
  end
  local lines = lib.flatten_table_and_split_strings(collect(config.save_extra_cmds, name))
  local data = config.save_extra_data and config.save_extra_data(name)
  if data then
    local literal = string.format("%q", data):gsub("\\\n", "\\n")
    lines[#lines + 1] = "lua require('auto-session').restore_extra_data(" .. literal .. ")"
  end
  script.publish_extra(path, version, lines)
end

local function save(session, requested, opts, prepare_autosave)
  local dir = lib.validate_root_dir(session.get_root_dir())
  local name, manual = names(session, requested)
  local filename = lib.escape_session_name(name) .. ".vim"
  -- Freeze relative roots before hooks can change the working directory.
  local path = vim.fn.fnamemodify(dir .. filename, ":p")
  script.check_destination(path)
  if opts.is_autosave and prepare_autosave then prepare_autosave() end
  lib.close_ignored_filetypes(config.close_filetypes_on_save)
  local results = collect(config.pre_save_cmds, name)
  if opts.is_autosave and vim.tbl_contains(results, false) then return false end
  local version, review = script.publish(path)
  session.manually_named_session = manual or config.single_session_mode
  saving.path = path
  -- Without the plugin there is no SessionWritePost listener to retire
  -- the old review. Do this before hooks can write a new companion.
  if review and not package.loaded["diffview.session"] then
    script.clear_review(path, version, review)
  end
  saving.version = version
  vim.api.nvim_exec_autocmds("SessionWritePost", { modeline = false })
  saving.version = nil
  companions(path, name, version)
  session.run_cmds("post_save", name)
  if opts.show_message ~= false then
    vim.notify("Saved session: " .. lib.get_session_display_name(filename))
  end
  return true
end

function M.save(session, name, opts, recover, prepare_autosave)
  -- Do not let a hook re-enter the same save and clobber its pending layout.
  if saving then return false end
  saving = {}
  local ok, result = pcall(save, session, name, opts or {}, prepare_autosave)
  local published = saving.path ~= nil
  saving.version = nil
  -- A late veto, a failed publish or a failed companion bypasses post_save.
  -- Unwind only the panel snapshot, with the reentrancy guard still held.
  if recover and (not ok or not result) then
    local restored, err = pcall(recover)
    if not restored then vim.notify(tostring(err), vim.log.levels.WARN) end
  end
  saving = nil
  if ok then return result end
  local reason = published and "Session script saved, but follow-up failed: "
    or "Session save failed: "
  vim.notify(reason .. tostring(result), vim.log.levels.ERROR)
  return false
end

-- All picker backends call the same copy helper after prompting. Let the
-- fork handle exclusive creation and its own companions under our lock.
function M.copy(original, source, name)
  if not name or name == "" then return false end
  local path = require("auto-session").get_root_dir() .. lib.escape_session_name(name) .. ".vim"
  local ok, result = pcall(script.copy, path, original, source, name)
  if not ok then vim.notify("Session copy failed: " .. tostring(result), vim.log.levels.ERROR) end
  return ok and result
end

-- The backend and host agree on active identity. Keep the file operation
-- here so Diffview cleanup shares the lock with saves and other deletions.
function M.delete(session, path, name)
  path = vim.fn.fnamemodify(path, ":p")
  name = name or lib.get_session_display_name(vim.fs.basename(path))
  local ok, deleted = pcall(script.delete, path, function()
    session.run_cmds("pre_delete", name)
  end)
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
    session.manually_named_session = false
    if config.auto_save then session.disable_auto_save() end
  end
  session.run_cmds("post_delete", name)
  vim.notify("Session deleted: " .. name)
  return true
end

function M.restore(original, path, opts)
  -- The fork validates the primary before running hooks or clearing windows.
  -- Keep our stricter adjacent-file and symlink checks before it can source x.vim.
  local ok, err = pcall(script.companion, path)
  if not ok then
    vim.notify(
      "Session restore cancelled, keeping the current layout. " .. tostring(err),
      vim.log.levels.ERROR
    )
    return false
  end
  -- The backend uses :silent source. With 'confirm', re-editing a dirty
  -- file in the script can silently accept the default answer (write).
  -- Let Neovim refuse that edit instead, even on the backend's retry.
  if not vim.o.confirm or not lib.has_modified_buffers() then return original(path, opts) end
  vim.o.confirm = false
  local restored, result = pcall(original, path, opts)
  vim.o.confirm = true
  if not restored then error(result, 0) end
  return result
end

return M
