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

function M.attach(session, store)
  if type(session.save_session) ~= "function" then return false end
  local owned = owners[session]
  if owned and session.save_session == owned.wrapper then return true end
  owned = { original = session.save_session }
  local function wrapper(name, opts, ...)
    -- The command can retain this callback even after detach.
    if owned.detached then return owned.original(name, opts, ...) end
    if opts and opts.is_autosave and M.suppressed(name) then return false end
    if store then return store.save(session, name, opts) end
    return owned.original(name, opts, ...)
  end
  owned.wrapper = wrapper
  session.save_session = wrapper
  if store and type(session.restore_session_file) == "function" then
    owned.restore = session.restore_session_file
    owned.guard = function(path, opts)
      return store.restore(owned.restore, path, opts)
    end
    session.restore_session_file = owned.guard
  end
  owners[session] = owned
  return true
end

function M.detach(session)
  local owned = owners[session]
  if owned then owned.detached = true end
  if owned and session.save_session == owned.wrapper then session.save_session = owned.original end
  if owned and owned.guard and session.restore_session_file == owned.guard then
    session.restore_session_file = owned.restore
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

local function scope_core()
  if require("config.settings").boolean("sessions.global_buffers", false) then return nil end
  -- A save/restore must not load a disabled or unavailable optional plugin.
  local core = package.loaded["scope.core"]
  if
    type(core) == "table"
    and type(core.cache) == "table"
    and type(core.revalidate) == "function"
    and type(core.on_tab_enter) == "function"
  then
    return core
  end
end

-- Persist ordinary files only. Scope refreshes the live tab without firing tab hooks.
function M.save_scopes()
  vim.g.ScopeState = nil
  local core = scope_core()
  if not core then return end
  core.revalidate()
  local cache = {}
  local utils = require("scope.utils")
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    local buffers = type(core.cache[tab]) == "table" and core.cache[tab] or {}
    local files = vim.tbl_filter(require("config.util").is_file_buffer, buffers)
    cache[#cache + 1] = utils.get_buffer_names(files)
  end
  -- last_tab is a runtime handle, not a portable session identifier.
  vim.g.ScopeState = vim.json.encode({ cache = cache, last_tab = 0 })
end

function M.restore_scopes()
  local core = scope_core()
  if not core or vim.g.ScopeState == nil then return end
  local encoded, tabs, current =
    vim.g.ScopeState, vim.api.nvim_list_tabpages(), vim.api.nvim_get_current_tabpage()
  local previous_cache = core.cache
  local ok, cache = pcall(function()
    local saved = vim.json.decode(encoded)
    assert(
      type(saved) == "table" and type(saved.cache) == "table" and vim.islist(saved.cache),
      "expected a list of tab buffer lists"
    )
    -- Validate the entire input before creating buffers or changing visibility.
    for _, names in ipairs(saved.cache) do
      assert(type(names) == "table" and vim.islist(names), "expected a tab buffer list")
      for _, name in ipairs(names) do
        assert(
          type(name) == "string" and not name:find("%z"),
          "expected a filename without NUL bytes"
        )
      end
    end
    local restored = {}
    local utils = require("scope.utils")
    for index, tab in ipairs(tabs) do
      -- Older maps may contain terminal buffers, which cannot be recreated by name.
      local files = vim.tbl_filter(function(name)
        return not name:match("^term://")
      end, saved.cache[index] or {})
      restored[tab] = utils.get_buffer_ids(files)
    end
    return restored
  end)
  if not ok then
    vim.notify(
      "Session buffer groups could not be restored: " .. tostring(cache),
      vim.log.levels.WARN
    )
    return false
  end
  -- bufadd can fire BufNew hooks, including a nested session or tab switch.
  if
    scope_core() ~= core
    or core.cache ~= previous_cache
    or vim.g.ScopeState ~= encoded
    or vim.api.nvim_get_current_tabpage() ~= current
    or not vim.deep_equal(vim.api.nvim_list_tabpages(), tabs)
  then
    vim.notify(
      "Session buffer groups skipped: the session or tabs changed during restore",
      vim.log.levels.WARN
    )
    return false
  end
  core.cache, core.last_tab = cache, 0
  local function still_current()
    return core.cache == cache
      and package.loaded["scope.core"] == core
      and vim.api.nvim_get_current_tabpage() == current
  end
  local visible = {}
  for _, buf in ipairs(cache[current] or {}) do
    visible[buf] = true
  end
  -- Retained buffers stay listed: avoid redundant BufDelete/BufAdd events.
  -- buflisted() also returns zero for a buffer wiped by a previous hook.
  local listed = vim.fn.buflisted
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if not visible[buf] and listed(buf) == 1 then
      vim.bo[buf].buflisted = false
      -- BufDelete can synchronously restore another session or switch tabs.
      if not still_current() then return false end
    end
  end
  core.on_tab_enter()
  return still_current()
end

-- Filetypes the post-restore rescue pass never re-lists (see post_restore).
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

-- Restore visibility for files missing from the saved map. A visible file
-- belongs to every tab showing it, a hidden one to the current tab.
function M.reconcile_scopes()
  if require("config.settings").boolean("sessions.global_buffers", false) then return end
  local core = package.loaded["scope.core"]
  if type(core) ~= "table" then return end
  -- NOTE: core.cache is scope.nvim INTERNAL state (tabpage →
  -- list-of-bufnrs today). It has no stability guarantee, so
  -- every access below is type-guarded: if an upstream update
  -- reshapes it, this rescue pass degrades to a no-op instead of
  -- erroring in the middle of session restore.
  local cache = core.cache
  if type(cache) ~= "table" then return end
  -- A file can belong to several tabs. Subtract saved memberships from
  -- the windows that need them, coalescing splits of the same file.
  local cur = vim.api.nvim_get_current_tabpage()
  local missing, accounted = {}, {}
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
      local buf = vim.api.nvim_win_get_buf(win)
      missing[buf] = missing[buf] or {}
      missing[buf][tab] = true
    end
    if type(cache[tab]) == "table" then
      for _, buf in ipairs(cache[tab]) do
        accounted[buf] = true
        if missing[buf] then
          missing[buf][tab] = nil
          if not next(missing[buf]) then missing[buf] = nil end
        end
      end
    end
  end
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    -- A preserved unnamed draft has no entry in the serialized filename
    -- map, but its edits still need a reachable tab in this editor.
    -- Git message buffers (commit/rebase/tag) are left alone: they
    -- are deliberately unlisted elsewhere and are one-shot by nature.
    if (missing[b] or not accounted[b]) and rescuable_buffer(b) then
      local tabs = missing[b] or { [cur] = true }
      for tab in pairs(tabs) do
        if type(cache[tab]) ~= "table" then cache[tab] = {} end
        table.insert(cache[tab], b)
      end
      -- Repairing only an inactive tab must preserve existing active membership.
      if tabs[cur] or not accounted[b] then vim.bo[b].buflisted = tabs[cur] == true end

      -- Listing a rescued draft fires BufAdd. A nested restore can now own
      -- a different cache, even if we are still in the same tab.
      if
        core.cache ~= cache
        or package.loaded["scope.core"] ~= core
        or vim.api.nvim_get_current_tabpage() ~= cur
      then
        return false
      end
    end
  end
end

return M
