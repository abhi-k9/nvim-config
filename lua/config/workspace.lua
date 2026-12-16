-- Build the read-only :WorkspaceInfo report. snapshot() collects state
-- from the source window, lines() formats it, and show() opens the viewer.
-- Inspect optional plugins through package.loaded so viewing the report
-- does not start them.
local M = {}

local function attempt(fn)
  local ok, value = pcall(fn)
  return ok and value or nil, not ok and tostring(value) or nil
end

local function text(value)
  if type(value) == "string" then return (value:gsub("%c", " ")) end
  if value == nil then return "(none)" end
  if type(value) == "function" or type(value) == "thread" then return "(computed at launch)" end
  return type(value) == "table" and "(structured value)" or tostring(value)
end

-- Evaluate each search policy in the source window and group actions with
-- the same policy and directory. Leave user callbacks for the actual search.
local function search_roots(data)
  local search = require("config.search")
  local snapshot = search.snapshot()
  local rows = {}
  for _, action in ipairs({ "Find", "Grep", "Replace" }) do
    local policy = search.root_policy(action:lower(), snapshot)
    local path, err
    if policy == "scope" and (data.scope or data.scope_error) then
      path, err = data.scope and data.scope.root, data.scope_error
    elseif policy == "project" or policy == "scope" then
      path, err = data.project_root, data.project_error
    elseif type(policy) ~= "function" then
      path, err = attempt(function()
        return require("config.settings").resolve(policy)
      end)
    end
    local group
    for _, row in ipairs(rows) do
      if path and row.policy == policy and row.path == path then group = row end
    end
    if group then
      group.actions = group.actions .. ", " .. action
    else
      rows[#rows + 1] = { actions = action, policy = policy, path = path, error = err }
    end
    if action == "Replace" and path then
      data.replace_unavailable = not search.replace_accepts_root(path, data.window_cwd)
    end
  end
  return rows
end

local function scope_membership(scoper, path)
  if path:match("^file://") then path = vim.uri_to_fname(path) end
  local decision = scoper.explain(path)
  local reason = decision.include and "include " .. decision.include
    or (decision.matched and "no include restriction" or "no matching include")
  if decision.exclude then
    reason = (decision.include and reason .. ", " or "") .. "exclude " .. decision.exclude
    if decision.relative then reason = reason .. " on " .. decision.relative end
  end
  return ("%s (%s)"):format(decision.matched and "in scope" or "out of scope", reason)
end

function M.snapshot(win, source_buf)
  win = win or vim.api.nvim_get_current_win()
  local data = { global_cwd = vim.fn.getcwd(-1, -1), clients = {}, trees = {} }
  if not vim.api.nvim_win_is_valid(win) then
    data.origin_error = "Original window was closed"
    return data
  end
  local tab = vim.api.nvim_win_get_tabpage(win)
  local buf = vim.api.nvim_win_get_buf(win)
  if source_buf and buf ~= source_buf then
    data.origin_error = "Original window changed buffers"
    return data
  end
  data.filename = vim.api.nvim_buf_get_name(buf)
  data.window_cwd = vim.fn.getcwd(win, vim.api.nvim_tabpage_get_number(tab))
  data.tab_cwd = vim.fn.getcwd(-1, vim.api.nvim_tabpage_get_number(tab))
  data.project_root, data.project_error = attempt(function()
    return vim.api.nvim_win_call(win, function()
      return require("config.settings").project_root()
    end)
  end)
  data.debug_root, data.debug_error = attempt(function()
    return vim.api.nvim_win_call(win, function()
      return require("config.dap").root()
    end)
  end)
  if not data.debug_error then
    data.launch_file, data.launch_error = attempt(function()
      return vim.api.nvim_win_call(win, function()
        return require("config.dap").launch_file(data.debug_root)
      end)
    end)
  end

  local manager = package.loaded["neo-tree.sources.manager"]
  if type(manager) == "table" and type(manager.get_state_for_window) == "function" then
    for _, tree_win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
      local state, err = attempt(function()
        return manager.get_state_for_window(tree_win)
      end)
      data.neotree_error = data.neotree_error or err
      if type(state) == "table" then
        data.trees[#data.trees + 1] = { source = state.name, root = state.path }
      end
    end
  end
  data.neotree = #data.trees > 0 and "visible"
    or manager and (type(manager) == "table" and type(manager.get_state_for_window) == "function" and "not visible (saved root not queried)" or "status API unavailable")
    or "not loaded"
  local scoper = package.loaded.scoper
  if type(scoper) == "table" and type(scoper.status_snapshot) == "function" then
    data.scope, data.scope_error = attempt(function()
      return vim.api.nvim_win_call(win, scoper.status_snapshot)
    end)
    if not data.scope_error and type(data.scope) ~= "table" then
      data.scope, data.scope_error = nil, "status snapshot unavailable"
    end
    -- Changing the global directory to match a tab's directory can skip
    -- DirChanged. Compare the configured project with Scoper's active root
    -- and resolve symlinks before reporting a mismatch.
    local active = data.scope and data.scope.root
    if
      type(active) == "string"
      and type(data.project_root) == "string"
      and active ~= data.project_root
    then
      local expected = vim.uv.fs_realpath(data.project_root)
      local actual = vim.uv.fs_realpath(active)
      data.scope_root_mismatch = expected and actual and expected ~= actual
    end
    -- Ask Scoper for the decisive rule only when inspecting a real file.
    -- Report refresh runs from a different window than the original query.
    if
      data.scope
      and data.scope.enabled
      and type(scoper.explain) == "function"
      and require("config.util").is_file_buffer(buf)
    then
      data.membership, data.membership_error = attempt(function()
        return vim.api.nvim_win_call(win, function()
          return scope_membership(scoper, data.filename)
        end)
      end)
    end
  end
  data.scoper = not scoper and "not loaded"
    or type(scoper) == "table" and type(scoper.status_snapshot) == "function" and "loaded"
    or "status API unavailable"

  -- Keep the search rows and build information on the same Scoper snapshot.
  data.search_roots, data.search_error = attempt(function()
    return vim.api.nvim_win_call(win, function()
      return search_roots(data)
    end)
  end)

  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
    data.clients[#data.clients + 1] =
      { name = client.name, root = client.root_dir or (client.config or {}).root_dir }
  end
  table.sort(data.clients, function(a, b)
    return a.name < b.name
  end)
  local dap = package.loaded.dap
  data.dap = not dap and "not loaded"
    or type(dap) == "table" and type(dap.session) == "function" and "no active session"
    or "status API unavailable"
  if type(dap) == "table" and type(dap.session) == "function" then
    local session, err = attempt(dap.session)
    data.dap_error = err
    if type(session) == "table" then
      local config = type(session.config) == "table" and session.config or {}
      data.dap = "active"
      data.launch = {
        name = rawget(config, "name"),
        type = rawget(config, "type"),
        program = rawget(config, "program"),
        cwd = rawget(config, "cwd"),
      }
    end
  end
  return data
end

function M.lines(data)
  if data.origin_error then
    return {
      "Workspace context",
      "",
      data.origin_error
        .. ". Close this report and run :WorkspaceInfo from the source window again.",
      "Global cwd: " .. text(data.global_cwd),
    }
  end
  local lines = {
    "Workspace context (read-only)",
    "",
    "File: " .. text(data.filename),
    "Window cwd: " .. text(data.window_cwd),
    "Tab cwd: " .. text(data.tab_cwd),
    "Global cwd: " .. text(data.global_cwd),
    "Configured project root: " .. text(data.project_error or data.project_root),
    "",
    "Ordinary search roots:",
  }
  if data.search_error then lines[#lines + 1] = "  " .. text(data.search_error) end
  for _, row in ipairs(data.search_roots or {}) do
    local dynamic = type(row.policy) == "function"
    lines[#lines + 1] = ("  %s (%s): %s"):format(
      row.actions,
      dynamic and "callback" or text(row.policy),
      dynamic and "computed on invocation" or text(row.error or row.path)
    )
  end
  if data.replace_unavailable then
    lines[#lines + 1] = "  Replace unavailable: change cwd to its root before opening grug-far."
  end
  vim.list_extend(lines, { "", "Neo-tree: " .. text(data.neotree_error or data.neotree) })
  for _, tree in ipairs(data.trees) do
    lines[#lines + 1] = "  " .. text(tree.source) .. ": " .. text(tree.root)
  end
  lines[#lines + 1] = "Scoper: " .. text(data.scope_error or data.scoper)
  if data.scope then
    local scope = data.scope
    vim.list_extend(lines, {
      "  Project: " .. text(scope.root),
      "  Scope: " .. text(scope.scope) .. " (filter " .. (scope.enabled and "ON" or "OFF") .. ")",
    })
    if data.scope_root_mismatch then
      lines[#lines + 1] =
        "  Configured and active Scoper roots differ. Check the project before changing scope or build."
    end
    if data.membership or data.membership_error then
      lines[#lines + 1] = "  Source file: " .. text(data.membership or data.membership_error)
    end
    lines[#lines + 1] = "  Explicit build: " .. text(scope.database)
    local lsp = scope.lsp or {}
    local selection = lsp.selection or {}
    lines[#lines + 1] = "  Resolved database: "
      .. text(selection.path or selection.requested or lsp.source)
    if not selection.path and selection.reason then
      lines[#lines + 1] = "  Selection: " .. text(selection.reason)
    end
    local progress = text(lsp.freshness or lsp.reason)
    if lsp.kept and lsp.total then
      progress = progress .. (" (%d/%d entries)"):format(lsp.kept, lsp.total)
    end
    lines[#lines + 1] = "  Preparation: " .. progress
    if lsp.worker then
      local worker = lsp.worker
      lines[#lines + 1] = "  Worker: " .. text(worker.outcome) .. " (" .. text(worker.ms) .. " ms)"
    end
    if scope.unsaved then
      lines[#lines + 1] = "  Unsaved scope edits. Preserve them before :ScoperReload!."
    end
    if selection.ambiguous or selection.requested and not selection.path then
      lines[#lines + 1] = "  Use b in :ScoperShow to select a build."
    elseif
      lsp.freshness == "stale"
      or lsp.reason == "invalid_database"
      or lsp.reason == "worker_failed"
    then
      lines[#lines + 1] = "  Check the build output, then retry with :ScoperLspReload."
    end
  end
  vim.list_extend(lines, { "", "Language servers attached to this file:" })
  if #data.clients == 0 then lines[#lines + 1] = "  (none; :checkhealth vim.lsp for setup)" end
  for _, client in ipairs(data.clients) do
    lines[#lines + 1] = "  " .. client.name .. " — " .. text(client.root)
  end
  vim.list_extend(lines, {
    "",
    "Debugger: " .. text(data.dap_error or data.dap),
    "  Next launch root: " .. text(data.debug_error or data.debug_root),
    "  Launch file: "
      .. (
        not data.launch_file and not data.launch_error and not data.debug_error and "disabled"
        or text(data.launch_error or data.launch_file)
      ),
  })
  if data.launch then
    for _, key in ipairs({ "name", "type", "program", "cwd" }) do
      lines[#lines + 1] = "  Active " .. key .. ": " .. text(data.launch[key])
    end
  end
  vim.list_extend(lines, {
    "",
    "These directories can differ by design. This report does not change them.",
    "Tool/setup details: :checkhealth config | Debug logs: :DapShowLog",
  })
  return lines
end

-- Refresh from the original split. The report has its own window and
-- buffer, so using the focused window on refresh would inspect the report.
function M.show(win, source_buf)
  win = win or vim.api.nvim_get_current_win()
  if not source_buf and vim.api.nvim_win_is_valid(win) then
    source_buf = vim.api.nvim_win_get_buf(win)
  end
  return require("config.readonly").open(M.lines(M.snapshot(win, source_buf)), {
    title = "Workspace summary",
    footer = " q / Esc: close | r: refresh | h: guide ",
    short_footer = " q close r refresh h guide ",
    actions = {
      r = {
        desc = "Refresh original workspace context",
        run = function()
          M.show(win, source_buf)
        end,
      },
      h = {
        desc = "Read workspace guide",
        run = function()
          require("config.guides").show("workspace")
        end,
      },
    },
  })
end

return M
