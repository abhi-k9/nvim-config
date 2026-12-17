-- AutoSession calls these hooks from lua/plugins/session.lua. Scope tracks
-- which files belong to each tab. Bufferline restores pins and ordering
-- after Scope rebuilds those groups.
local M = {}

-- Only treat a directory as a startup placeholder (or remember the last
-- file on quit) when the sole other window is the explorer sidebar.
function M.only_sidebar()
  local api = vim.api
  local wins = api.nvim_tabpage_list_wins(0)
  if #wins ~= 2 then return end
  local other = wins[1] == api.nvim_get_current_win() and wins[2] or wins[1]
  local buf = api.nvim_win_get_buf(other)
  if vim.bo[buf].filetype == "neo-tree" and vim.b[buf].neo_tree_position == "left" then
    return other
  end
end

function M.suppressed(session_name)
  -- Automatic saves usually pass nil. Restores pass a display name.
  -- The user's predicate sees the active window's working directory.
  -- AutoSession names unnamed sessions after the global working directory.
  local predicate = require("config.settings").get("sessions.suppress")
  return type(predicate) == "function"
    and predicate({ cwd = vim.fn.getcwd(0, 0), session_name = session_name }) == true
end

-- When Neovim opens with file arguments, save only if enough tabs or files
-- are open. A quick edit should leave the saved project layout intact.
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

-- Check package.loaded so saving a session cannot start Scope when the user
-- has chosen a single buffer list for all tabs.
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

-- A buffer event can load another session or reconfigure Scope in the
-- same tab. Stop the restore if its session, plugin or saved data changed.
local function restore_guard(scope, encoded)
  local path = vim.v.this_session
  return function()
    return vim.v.this_session == path and loaded_scope() == scope and vim.g.ScopeState == encoded
  end
end

-- With 'globals' in sessionoptions, :mksession writes ScopeState into the
-- session script. Clear it first so a disabled Scope leaves no stale groups.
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

-- Keep temporary Git messages out of the restored buffer list.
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

-- Scope assigns visible and hidden buffers to tabs. The filter above
-- lets ordinary files and unsaved drafts reappear in Bufferline.
function M.reconcile_scopes()
  local scope = loaded_scope()
  if scope then return scope.reconcile(rescuable_buffer, restore_guard(scope, vim.g.ScopeState)) end
end

-- AutoSession continues to the next hook after a failure. Keep dependent
-- steps in one hook so a failed Scope restore stops Bufferline as well.
function M.restore_buffers()
  if M.restore_scopes() == false or M.reconcile_scopes() == false then return end

  -- Scope can recreate hidden buffers after SessionLoadPost. Resolve pins
  -- and positions only after visibility is settled, without loading a UI.
  local line = package.loaded.bufferline
  if type(line) ~= "table" then return end
  local current = restore_guard(loaded_scope(), vim.g.ScopeState)
  if type(line.restore_pins) == "function" then line.restore_pins() end
  if package.loaded.bufferline == line and current() and type(line.restore_order) == "function" then
    line.restore_order()
  end
end

return M
