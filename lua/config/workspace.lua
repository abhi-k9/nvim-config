-- Build the read-only :WorkspaceInfo report. snapshot() collects state
-- from the source window, lines() formats it, and show() opens the viewer.
-- Inspect optional plugins through package.loaded so viewing the report
-- does not start them.
local M = {}

local function attempt(fn, ...)
  local ok, value = pcall(fn, ...)
  return ok and value or nil, not ok and tostring(value) or nil
end

-- Reading a report must distinguish a disabled plugin from an incomplete
-- installation without requiring the plugin or reaching into private state.
local function status_reader(plugin, method)
  if not plugin then return nil, "not loaded" end
  local read = type(plugin) == "table" and plugin[method]
  if type(read) ~= "function" then return nil, "status API unavailable" end
  return read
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
  if path:match("^file://") then path = vim.uri.to_fname(path) end
  local decision = scoper.explain(path)
  local reason = decision.include and "include " .. decision.include
    or (decision.matched and "no include restriction" or "no matching include")
  if decision.exclude then
    reason = (decision.include and reason .. ", " or "") .. "exclude " .. decision.exclude
    if decision.relative then reason = reason .. " on " .. decision.relative end
  end
  return ("%s (%s)"):format(decision.matched and "in scope" or "out of scope", reason)
end

-- Keep explicit snapshot callers' resolver behavior. Interactive inspection
-- must leave trusted project and launch callbacks for the actual action.
local function roots(data, inspect)
  local settings = require("config.settings")
  local dynamic = inspect and type(settings.project_root_setting()) == "function"
  if dynamic then
    data.project_error = "computed on invocation"
  else
    data.project_root, data.project_error = attempt(settings.project_root)
  end
  local debug_root = inspect and settings.get("debug.root")
  local deferred = type(debug_root) == "function"
    or dynamic and (debug_root == "project" or debug_root == "scope")
  if deferred then
    data.debug_error = "computed at launch"
  else
    data.debug_root, data.debug_error = attempt(function()
      return require("config.dap").root()
    end)
  end
  local launch = inspect and settings.get("debug.launch_file")
  if type(launch) == "function" or deferred and launch ~= false then
    data.launch_error = "computed at launch"
  elseif not data.debug_error then
    data.launch_file, data.launch_error = attempt(function()
      return require("config.dap").launch_file(data.debug_root)
    end)
  end
end

local function capabilities(client, buf)
  if type(client.supports_method) ~= "function" then return "capabilities unavailable" end
  local supported = {}
  for _, method in ipairs({
    "formatting",
    "rangeFormatting",
    "definition",
    "references",
    "hover",
    "codeAction",
  }) do
    if client:supports_method("textDocument/" .. method, buf) then
      supported[#supported + 1] = method
    end
  end
  return #supported > 0 and table.concat(supported, ", ") or "none of the inspected methods"
end

-- Observe the buffer's current swap, not just the requested policy. A
-- successful option change alone doesn't mean a checkpoint was written.
local function recovery(buf)
  local bo, b = vim.bo[buf], vim.b[buf]
  local items = { bo.modified and "unsaved edits" or "unmodified" }
  if b.big_file then
    items[#items + 1] = "large file (" .. text(b.big_file_recovery or "restricted") .. ")"
  end
  local swap = vim.fn.swapname(buf)
  if swap ~= "" then
    -- Neovim can keep an open descriptor after the swap path disappears.
    local stat = vim.uv.fs_stat(swap)
    items[#items + 1] = stat and stat.type == "file" and "swap active"
      or "swap path unavailable • save a copy"
  elseif vim.o.updatecount == 0 then
    items[#items + 1] = "swap disabled by updatecount"
  elseif bo.swapfile then
    items[#items + 1] = "swap requested, no swap open"
  else
    items[#items + 1] = "swap off" .. (b.big_file and " • :BigFileSwap to checkpoint" or "")
  end
  if b.swap_unreadable then items[#items + 1] = "unreadable swap reported" end
  return table.concat(items, " | ")
end

local function inspect_trees(data, tab)
  local read, unavailable =
    status_reader(package.loaded["neo-tree.sources.manager"], "get_state_for_window")
  if not read then
    data.neotree = unavailable
    return
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
    local state, err = attempt(read, win)
    data.neotree_error = data.neotree_error or err
    if type(state) == "table" then
      data.trees[#data.trees + 1] = { source = state.name, root = state.path }
    end
  end
  data.neotree = #data.trees > 0 and "visible" or "not visible (saved root not queried)"
end

local function inspect_scope(data, buf)
  local scoper = package.loaded.scoper
  local read, unavailable = status_reader(scoper, "status_snapshot")
  data.scoper = unavailable or "loaded"
  if not read then return end
  data.scope, data.scope_error = attempt(read)
  if type(data.scope) ~= "table" then
    data.scope, data.scope_error = nil, data.scope_error or "status snapshot unavailable"
    return
  end
  -- Changing the global directory to match a tab's directory can skip
  -- DirChanged. Compare the configured project with Scoper's active root
  -- and resolve symlinks before reporting a mismatch.
  local active = data.scope.root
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
    data.scope.enabled
    and type(scoper.explain) == "function"
    and require("config.util").is_file_buffer(buf)
  then
    data.membership, data.membership_error = attempt(scope_membership, scoper, data.filename)
  end
end

local function inspect_servers(data, buf)
  local intent = require("config.tool_intent")
  local tools = package.loaded["config.tooling"]
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
    local supported = attempt(capabilities, client, buf)
    if client.name == "clangd" then data.clangd = true end
    local package_name = intent.server_packages[client.name]
    if package_name and type(tools) == "table" and tools.runtime_missing then
      if tools.uses_node and tools.uses_node(package_name) then data.node = true end
      local missing = tools.runtime_missing(package_name)
      if #missing > 0 then
        supported = (supported or "") .. " • missing on PATH: " .. table.concat(missing, ", ")
      end
    end
    data.clients[#data.clients + 1] = {
      name = client.name,
      root = client.root_dir or (client.config or {}).root_dir,
      methods = supported or "capabilities unavailable",
    }
  end
  table.sort(data.clients, function(a, b)
    return a.name < b.name
  end)
  local override = require("config.settings").get("lsp.servers.clangd")
  local types = type(override) == "table" and rawget(override, "filetypes")
  if type(types) ~= "table" then types = intent.clangd_filetypes end
  if data.clangd or vim.tbl_contains(types, data.ft) then
    local disabled = override == false
    data.clangd_status = data.clangd and "attached" or "not attached"
    if disabled then
      data.clangd_status = data.clangd_status .. " (automatic activation disabled)"
    elseif not data.clangd then
      if vim.b[buf].big_file then
        data.clangd_status = "blocked by large-file mode"
      elseif not vim.lsp.is_enabled("clangd") then
        data.clangd_status = "not enabled for automatic start"
      elseif vim.fn.executable("clangd") == 0 then
        data.clangd_status = "not attached, clangd missing on PATH"
      end
    end
  end
end

local function inspect_debugger(data)
  -- A deferred workspace switch can leave the debugger on an earlier
  -- project. Ask only for its profile name, never capture live signs here.
  local persistence = require("config.dap").loaded_breakpoints()
  if persistence and type(persistence.active_profile) == "function" then
    data.breakpoint_profile = attempt(persistence.active_profile)
      or "unavailable (see :PBProfileCurrent)"
  end
  local read, unavailable = status_reader(package.loaded.dap, "session")
  data.dap = unavailable or "no active session"
  if not read then return end
  local session, err = attempt(read)
  data.dap_error = err
  if type(session) ~= "table" then return end
  local config = type(session.config) == "table" and session.config or {}
  data.dap = "active"
  data.launch = {
    name = rawget(config, "name"),
    type = rawget(config, "type"),
    program = rawget(config, "program"),
    cwd = rawget(config, "cwd"),
  }
end

local function source_buffer(win, expected)
  if not vim.api.nvim_win_is_valid(win) then return nil, "Original window was closed" end
  local buf = vim.api.nvim_win_get_buf(win)
  if expected and buf ~= expected then return nil, "Original window changed buffers" end
  return buf
end

function M.snapshot(win, source_buf, inspect)
  win = win or vim.api.nvim_get_current_win()
  local data = { global_cwd = vim.fn.getcwd(-1, -1), clients = {}, trees = {} }
  local buf, err = source_buffer(win, source_buf)
  data.origin_error = err
  if err then return data end
  local tab = vim.api.nvim_win_get_tabpage(win)
  data.filename = vim.api.nvim_buf_get_name(buf)
  local number = vim.api.nvim_tabpage_get_number(tab)
  data.window_cwd = vim.fn.getcwd(win, number)
  data.tab_cwd = vim.fn.getcwd(-1, number)
  data.ft = vim.bo[buf].filetype
  data.recovery = recovery(buf)
  data.highlight = vim.treesitter.highlighter.active[buf] ~= nil
  data.large = vim.b[buf].big_file
  data.language = vim.treesitter.language.get_lang(data.ft)
  vim.api.nvim_win_call(win, function()
    roots(data, inspect)
    data.format, data.format_error = attempt(function()
      return require("config.format_info").snapshot(buf)
    end)
  end)

  -- Re-enter the source after any user resolvers. Neo-tree looks up a
  -- sidebar in the current tab even when given an explicit window ID.
  local _, changed = source_buffer(win, buf)
  if changed then
    data.origin_error = changed
    return data
  end
  vim.api.nvim_win_call(win, function()
    inspect_trees(data, tab)
    inspect_scope(data, buf)
    data.search_roots, data.search_error = attempt(search_roots, data)
  end)
  inspect_servers(data, buf)
  inspect_debugger(data)
  return data
end

local function append_scope(lines, data)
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
    if lsp.mode then lines[#lines + 1] = "  clangd mode: " .. text(lsp.mode) end
    if lsp.startup and lsp.startup.state then
      lines[#lines + 1] = "  clangd startup: " .. text(lsp.startup.state)
    end
    local restart = lsp.restart
    if restart then
      lines[#lines + 1] = "  clangd restart: " .. text(restart.state)
      for _, client in ipairs(restart.clients or {}) do
        lines[#lines + 1] = ("    Client #%s · %s · %s"):format(
          text(client.id),
          text(client.phase),
          client.registered and "registered" or "removed"
        )
      end
      if restart.state == "stalled" then
        lines[#lines + 1] =
          "  Save edits. Check :ScoperShow before retrying :ScoperLspReload after exit."
      end
    end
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
    if (selection.path or scope.database) and vim.fn.exists(":ScoperCompileInfo") == 2 then
      lines[#lines + 1] = "  In the source buffer, use :ClangCompileInfo for recorded commands."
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
    "Filetype: " .. text(data.ft ~= "" and data.ft or "(unset)"),
    "Tree-sitter: "
      .. (data.highlight and "active" or "inactive")
      .. (data.language ~= data.ft and data.language and " (" .. text(data.language) .. ")" or ""),
    "Recovery: " .. data.recovery,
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
  append_scope(lines, data)
  if data.clangd_status then lines[#lines + 1] = "clangd: " .. data.clangd_status end
  vim.list_extend(lines, { "", "Language servers attached to this file:" })
  if #data.clients == 0 then
    lines[#lines + 1] = data.large and "  None • large-file mode blocks LSP attachment"
      or "  None • :checkhealth vim.lsp for setup"
  end
  for _, client in ipairs(data.clients) do
    lines[#lines + 1] = "  " .. text(client.name) .. " — " .. text(client.root)
    lines[#lines + 1] = "    " .. client.methods
  end
  if data.node then
    lines[#lines + 1] =
      "  Node version unchecked here. See :checkhealth config for Mason requirements."
  end
  vim.list_extend(lines, { "", "Formatting • :FormatInfo" })
  if data.format then
    vim.list_extend(lines, require("config.format_info").summary(data.format))
  else
    lines[#lines + 1] = "  Formatter state unavailable"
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
  if data.breakpoint_profile then
    lines[#lines + 1] = "  Breakpoint profile: " .. text(data.breakpoint_profile)
  end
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
  return require("config.readonly").open(M.lines(M.snapshot(win, source_buf, true)), {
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
