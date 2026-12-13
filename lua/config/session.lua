-- Session policy and literal per-tab buffer persistence.
-- auto-session's pre-save hooks run after panel cleanup and cannot distinguish
-- manual from automatic saves. Apply our automatic-only veto at its public
-- save boundary instead, before it can change the visible layout.
local M = {}
local owners = setmetatable({}, { __mode = "kv" })

function M.suppressed(session_name)
  -- A normal automatic save passes nil; restore passes a display name.
  -- This context's cwd is active/window-local, while backend session names
  -- are based on the global cwd unless the user explicitly names a session.
  local predicate = require("config.settings").get("sessions.suppress")
  return type(predicate) == "function"
    and predicate({ cwd = vim.fn.getcwd(0, 0), session_name = session_name }) == true
end

function M.attach(session, store, recover, prepare_autosave)
  if type(session.save_session) ~= "function" then return false end
  local owned = owners[session]
  if owned and session.save_session == owned.methods.save_session.wrapper then
    owned.recover, owned.prepare_autosave = recover, prepare_autosave
    return true
  end
  owned = { methods = {}, recover = recover, prepare_autosave = prepare_autosave }
  local function guard(key, handler)
    local original = session[key]
    if type(original) ~= "function" or not handler then return end
    local function wrapper(...)
      -- The command can retain this callback even after detach.
      if owned.detached then return original(...) end
      return handler(original, ...)
    end
    owned.methods[key] = { original = original, wrapper = wrapper }
    session[key] = wrapper
  end
  guard("save_session", function(original, name, opts, ...)
    if opts and opts.is_autosave and M.suppressed(name) then return false end
    if store then return store.save(session, name, opts, owned.recover, owned.prepare_autosave) end
    return original(name, opts, ...)
  end)
  if store then
    -- Command and picker paths both dispatch through the file-level API.
    guard("copy_session_file", store.copy)
    guard("restore_session_file", store.restore)
    guard("delete_session_file", function(_, path, name)
      return store.delete(session, path, name)
    end)
  end
  owners[session] = owned
  return true
end

function M.detach(session)
  local owned = owners[session]
  if not owned then return end
  owned.detached = true
  for key, entry in pairs(owned.methods) do
    if session[key] == entry.wrapper then session[key] = entry.original end
  end
  owners[session] = nil
end

-- File-argument launches should not replace a project layout for one quick edit.
function M.has_work_to_save()
  local settings = require("config.settings")
  local min_tabs = settings.limit("sessions.min_tabs", 2, 1)
  if min_tabs and #vim.api.nvim_list_tabpages() >= min_tabs then return true end
  local min_files = settings.limit("sessions.min_files", 2, 1)
  if min_files == false then return false end
  local files = 0
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[b].buflisted and require("config.util").is_file_buffer(b) then
      files = files + 1
      if files >= min_files then return true end
    end
  end
  return false
end

-- Scope is optional. Query only the public modules that startup loaded so
-- saving a global-buffer profile never triggers Lazy's module loader.
local function loaded_scope()
  if require("config.settings").boolean("sessions.global_buffers", false) then return end
  local scope, session = package.loaded.scope, package.loaded["scope.session"]
  if
    type(scope) == "table"
    and type(scope.reconcile) == "function"
    and type(session) == "table"
    and type(session.serialize_state) == "function"
    and type(session.deserialize_state) == "function"
  then
    return scope, session
  end
end

-- A native session, plugin reload or setting change can supersede us from
-- inside a buffer event even if the current tab handle stays the same.
local function restore_guard(scope, encoded)
  return function()
    return loaded_scope() == scope and vim.g.ScopeState == encoded
  end
end

function M.save_scopes()
  vim.g.ScopeState = nil
  local _, session = loaded_scope()
  if session then
    vim.g.ScopeState = session.serialize_state(nil, {
      filter = require("config.util").is_file_buffer,
      reset_last_tab = true,
    })
  end
end

function M.restore_scopes()
  local scope, session = loaded_scope()
  local encoded = vim.g.ScopeState
  if not scope or encoded == nil then return end
  local ok, applied = pcall(session.deserialize_state, encoded, {
    reset_last_tab = true,
    guard = restore_guard(scope, encoded),
    -- Older sessions can refer to terminal jobs that no longer exist.
    filter = function(name)
      return not vim.startswith(name, "term://")
    end,
  })
  if not ok then
    vim.notify(
      "Session buffer groups could not be restored: " .. tostring(applied),
      vim.log.levels.WARN
    )
    return false
  end
  if not applied then
    vim.notify(
      "Session buffer groups skipped because the session or tabs changed",
      vim.log.levels.WARN
    )
  end
  return applied
end

-- The rescue pass leaves one-shot Git messages unlisted.
local RESCUE_SKIP_FT = { gitcommit = true, gitrebase = true, gittag = true }

local function rescuable_buffer(buf)
  if not vim.api.nvim_buf_is_valid(buf) or RESCUE_SKIP_FT[vim.bo[buf].filetype] then
    return false
  end
  if vim.api.nvim_buf_get_name(buf) == "" then
    return vim.bo[buf].buftype == "" and vim.bo[buf].modified
  end
  return require("config.util").is_file_buffer(buf)
end

-- Scope supplies the visible-owner and hidden-file rules. This config
-- decides which files and preserved drafts belong in the bufferline.
function M.reconcile_scopes()
  local scope = loaded_scope()
  if scope then return scope.reconcile(rescuable_buffer, restore_guard(scope, vim.g.ScopeState)) end
end

return M
