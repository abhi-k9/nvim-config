-- AutoSession calls these hooks from lua/plugins/session.lua. Scope tracks
-- which files belong to each tab. Bufferline restores pins and ordering
-- after Scope rebuilds those groups.
local M = {}

-- A popup (including ScrollView) is not an editor split. WinClosed can
-- name a non-current window, e.g. when running :only from the sidebar.
function M.only_sidebar(win)
  local api = vim.api
  win = win or api.nvim_get_current_win()
  if api.nvim_win_get_config(win).relative ~= "" then return end
  local layout = vim.fn.winlayout(api.nvim_tabpage_get_number(api.nvim_win_get_tabpage(win)))
  local children = layout[2]
  if layout[1] ~= "row" or #children ~= 2 then return end
  local left, right = unpack(children)
  if left[1] ~= "leaf" or right[1] ~= "leaf" then return end
  local other = left[2] == win and right[2] or right[2] == win and left[2]
  if not other then return end
  local buf = api.nvim_win_get_buf(other)
  local position = vim.b[buf].neo_tree_position
  if vim.bo[buf].filetype == "neo-tree" and (position == "left" or position == "right") then
    return other
  end
end

-- A failed save or a background tab gets its sidebar-only layout back.
-- Never close a split that was repurposed while the tree was reopening.
function M.sidebar_rendered(state)
  local api = vim.api
  if not state.winid or not api.nvim_win_is_valid(state.winid) then return end
  local tab = api.nvim_win_get_tabpage(state.winid)
  local tree = vim.t[tab].session_sidebar
  if not tree then return end
  vim.t[tab].session_sidebar = nil
  if
    state.name == tree.source
    and state.current_position == tree.position
    and api.nvim_win_is_valid(tree.editor)
    and api.nvim_win_get_tabpage(tree.editor) == tab
    and api.nvim_win_get_buf(tree.editor) == tree.fallback.buf
    and require("config.buffer_version").unchanged(tree.fallback)
    and M.only_sidebar(tree.editor) == state.winid
  then
    api.nvim_win_close(tree.editor, false)
  end
end

-- :mksession restores a directory argument with $argadd. That creates
-- an unloaded buffer with a trailing separator even if the startup
-- listing was unlisted. It is not a file in the saved tab's group.
local separator = vim.fn.has("win32") == 1 and "[/\\]$" or "/$"
local function directory_argument(name)
  return name:match(separator) and vim.fn.isdirectory(name) == 1
end

local function session_file(buf)
  return require("config.util").is_file_buffer(buf)
    and not directory_argument(vim.api.nvim_buf_get_name(buf))
end

function M.suppressed(session_name)
  -- Autosave and empty cleanup pass nil for a directory session or the
  -- logical name for a named session. Automatic restore passes the display name.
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
    if vim.bo[b].buflisted and session_file(b) then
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
      filter = session_file,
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
      return not vim.startswith(name, "term://") and not directory_argument(name)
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
  return session_file(buf)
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
  -- Leave the argument list and any explicitly opened directory alone.
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if
      not vim.api.nvim_buf_is_loaded(buf)
      and vim.bo[buf].buflisted
      and directory_argument(vim.api.nvim_buf_get_name(buf))
    then
      vim.bo[buf].buflisted = false
    end
  end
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
