-- Debugger setup runs from lua/plugins/dap.lua, which defines keys and panels.
-- This module owns registration and user overrides. config.dap_defaults
-- builds fresh adapters and launches. config.dap_launch owns the picker.

local M = {}
local Settings = require("config.settings")
local instances = setmetatable({}, { __mode = "k" })

-- BufReadPost sets up persistence before the first breakpoint command loads
-- its API. Session restore and inspection can use that running plugin without
-- starting it in an empty editor or guessing the owner from the debug root.
function M.loaded_breakpoints()
  local api = package.loaded["persistent-breakpoints.api"]
  if type(api) == "table" then return api end
  if type(package.loaded["persistent-breakpoints"]) ~= "table" then return end
  local ok, loaded = pcall(require, "persistent-breakpoints.api")
  if ok and type(loaded) == "table" then return loaded end
end

function M.root()
  return Settings.resolve(Settings.get("debug.root", "cwd"))
end

-- Resolve the launch file for this project at the time of the request.
-- A false value lets a project opt out of launch files entirely.
function M.launch_file(root)
  root = root or M.root()
  local path = Settings.get("debug.launch_file", ".vscode/launch.json")
  if type(path) == "function" then path = path(root, vim.api.nvim_get_current_buf()) end
  if path == false then return nil end
  assert(type(path) == "string" and path ~= "", "debug.launch_file must return a path or false")
  -- Resolve the parent only. :DapEditLaunch can open a new file.
  return require("config.util").absolute_path(path, root, false)
end

function M.hover()
  local ok, widgets = pcall(require, "dap.ui.widgets")
  if not ok or type(widgets) ~= "table" or type(widgets.hover) ~= "function" then
    vim.notify(
      "Debug value preview unavailable. Check :Lazy or :ConfigHelp debugging.",
      vim.log.levels.WARN
    )
    return
  end
  local shown, view = pcall(widgets.hover)
  if not shown then
    vim.notify(
      "Debug value preview failed: " .. tostring(view) .. ". Inspect :DapShowLog.",
      vim.log.levels.WARN
    )
    return
  end
  if type(view) ~= "table" or not view.win or not vim.api.nvim_win_is_valid(view.win) then
    return view
  end
  local win, buf = view.win, vim.api.nvim_win_get_buf(view.win)
  local border = vim.api.nvim_win_get_config(win).border
  if not border or border == "none" then border = "rounded" end
  vim.api.nvim_win_set_config(win, {
    border = border,
    footer = " q / Esc: close ",
    footer_pos = "right",
  })
  for _, key in ipairs({ "q", "<Esc>" }) do
    vim.keymap.set("n", key, function()
      if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
        if type(view.close) == "function" then
          view.close()
        else
          vim.api.nvim_win_close(win, true)
        end
      end
    end, { buf = buf, desc = "Close debug value preview" })
  end
  return view
end

-- Expand workspace variables against debug.root. Leave file paths, environment
-- variables and interactive inputs to nvim-dap, including callable configs.
local function bind_workspace(value, root)
  if type(value) == "string" then
    return (
      value
        :gsub("%${workspaceFolderBasename}", function()
          return vim.fs.basename(root)
        end)
        :gsub("%${workspaceFolder}", function()
          return root
        end)
    )
  end
  if type(value) ~= "table" then return value end
  local result = {}
  for key, item in pairs(value) do
    result[bind_workspace(key, root)] = bind_workspace(item, root)
  end
  local mt = getmetatable(value)
  if mt and mt.__call then
    local wrapped = vim.tbl_extend("force", mt, {
      __call = function(_, ...)
        return bind_workspace(value(...), root)
      end,
    })
    return setmetatable(result, wrapped)
  end
  return setmetatable(result, mt)
end

local function configure_launch_provider(dap, owned)
  local providers = dap.providers and dap.providers.configs
  if not providers then return end -- also supports minimal adapter-only hosts
  -- Resolve trusted project overrides on every launch because projects can
  -- change in one editor session. Register once so a later user replacement
  -- survives another call to setup().
  if owned.provider_installed then return end
  local previous = providers["dap.launch.json"]
  providers["dap.launch.json"] = function(...)
    local configured = Settings.get("debug.root") ~= nil or Settings.get("debug.launch_file") ~= nil
    if not configured then
      if previous then return previous(...) end
      return {}
    end
    local root = M.root()
    local path = M.launch_file(root)
    if not path then return {} end
    local ok, configs = pcall(require("dap.ext.vscode").getconfigs, path)
    if not ok then
      vim.notify_once(
        "Cannot read debugger launch file: " .. tostring(configs),
        vim.log.levels.WARN
      )
      return {}
    end
    return bind_workspace(configs, root)
  end
  owned.provider_installed = true
end

local function configure_pause(dap, owned)
  -- A DAP pause request needs a thread ID. In all-stop mode, pausing the
  -- first thread stops the entire process. For per-thread debugging, use
  -- <leader>dT to enable the picker. A thread chosen in dap-ui always wins.
  if vim.g.dap_pause_pick_thread == nil then
    vim.g.dap_pause_pick_thread = Settings.get("debug.pause_pick_thread", false)
  end
  if owned.pause and dap.pause == owned.pause then return end
  local pause, pending = dap.pause
  local function wrapped(thread_id)
    -- A later pause (including an explicit thread) wins in the same session.
    pending = nil
    if thread_id then return pause(thread_id) end
    if vim.g.dap_pause_pick_thread then return pause() end
    local session = dap.session()
    if not session then return pause() end
    local request = {}
    pending = request
    session:request("threads", nil, function(_, response)
      -- A restart can replace the session before its thread list arrives.
      if pending ~= request or dap.pause ~= wrapped or dap.session() ~= session then return end
      pending = nil
      local first = response and response.threads and response.threads[1]
      pause(first and first.id or nil)
    end)
  end
  dap.pause, owned.pause = wrapped, wrapped
end

local function define_signs()
  -- Use ASCII signs when the user disables icons.
  local sign = vim.fn.sign_define
  local icons = Settings.get("ui.icons", true) ~= false
  local function glyph(symbol, ascii)
    return icons and symbol or ascii
  end
  -- stylua: ignore start
  sign("DapBreakpoint",          { text = glyph("●", "B"),  texthl = "DiagnosticError", linehl = "", numhl = "" })
  sign("DapBreakpointCondition", { text = glyph("◆", "*"),  texthl = "DiagnosticError", linehl = "", numhl = "" })
  sign("DapLogPoint",            { text = glyph("◆", "*"),  texthl = "DiagnosticInfo",  linehl = "", numhl = "" })
  sign("DapStopped",             { text = glyph("▶", ">"),  texthl = "DiagnosticWarn",
                                   linehl = "DapStoppedLine", numhl = "DiagnosticWarn" })
  -- stylua: ignore end
  sign(
    "DapBreakpointRejected",
    { text = glyph("○", "?"), texthl = "DiagnosticError", linehl = "", numhl = "" }
  )
end

local function preview_launch_file()
  local cwd = M.root()
  local path = M.launch_file(cwd)
  if not path then
    vim.notify("Project launch files are disabled", vim.log.levels.INFO)
    return
  end
  if vim.fn.filereadable(path) == 0 then
    vim.notify(
      ("No %s in debug root (%s). Use :DapEditLaunch or :ConfigHelp debugging."):format(path, cwd),
      vim.log.levels.WARN
    )
    return
  end
  local ok, vscode = pcall(require, "dap.ext.vscode")
  if not ok then
    vim.notify("dap.ext.vscode not available", vim.log.levels.ERROR)
    return
  end
  local parsed_ok, configs = pcall(vscode.getconfigs, path)
  if not parsed_ok then
    vim.notify(
      ("Failed to parse %s:\n%s\nUse :DapEditLaunch to correct it; :ConfigHelp debugging explains the format."):format(
        path,
        tostring(configs)
      ),
      vim.log.levels.ERROR
    )
    return
  end
  if not configs or #configs == 0 then
    vim.notify(("%s parsed OK but contains no configurations"):format(path), vim.log.levels.WARN)
    return
  end
  local lines = { ("launch.json OK — %d config(s):"):format(#configs) }
  for _, c in ipairs(configs) do
    table.insert(
      lines,
      ("  • %s (type=%s, request=%s)"):format(
        c.name or "<unnamed>",
        c.type or "?",
        c.request or "?"
      )
    )
  end
  vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO)
end

local function register_adapters(dap, owned, adapters)
  local adapter_overrides = Settings.get("debug.adapters", {})
  for name, adapter in pairs(adapters) do
    local override = adapter_overrides[name]
    if override == false then
      dap.adapters[name], owned.adapters[name] = nil, nil
    elseif
      override ~= nil
      or dap.adapters[name] == nil
      or dap.adapters[name] == owned.adapters[name]
    then
      adapter = override ~= nil and override or adapter
      dap.adapters[name], owned.adapters[name] = adapter, adapter
    end
  end
  for name, adapter in pairs(adapter_overrides) do
    if adapters[name] == nil then dap.adapters[name] = adapter ~= false and adapter or nil end
  end
end

local function replace_fallbacks(dap, owned, fallbacks)
  -- Remove only this module's old fallback objects, never user configurations.
  for _, configurations in pairs(dap.configurations) do
    for i = #configurations, 1, -1 do
      if owned.fallbacks[configurations[i]] then table.remove(configurations, i) end
    end
  end
  owned.fallbacks = {}
  if not fallbacks then return end
  for ft, configurations in pairs(fallbacks) do
    dap.configurations[ft] = dap.configurations[ft] or {}
    for _, config in ipairs(configurations) do
      local present = vim.tbl_contains(dap.configurations[ft], function(existing)
        return existing.name == config.name
      end, { predicate = true })
      if not present and dap.adapters[config.type] ~= nil then
        table.insert(dap.configurations[ft], config)
        owned.fallbacks[config] = true
      end
    end
  end
end

function M.setup()
  local dap = require("dap")
  local owned = instances[dap]
  if not owned then
    owned = { adapters = {}, fallbacks = {} }
    instances[dap] = owned
  end
  configure_pause(dap, owned)
  define_signs()
  vim.api.nvim_create_user_command("DapLoadLaunchJSON", preview_launch_file, {
    desc = "Validate & preview .vscode/launch.json",
  })
  configure_launch_provider(dap, owned)

  local adapters, fallbacks = require("config.dap_defaults")(dap, M.root)
  register_adapters(dap, owned, adapters)
  replace_fallbacks(dap, owned, fallbacks)
  -- Explicit per-language lists replace all generated entries. The user's
  -- final callback sees the same configuration the picker will use.
  for ft, configurations in pairs(Settings.get("debug.configurations", {})) do
    assert(
      configurations == false or vim.islist(configurations),
      "debug.configurations entries must be lists or false"
    )
    dap.configurations[ft] = configurations == false and {} or configurations
  end
  local configure = Settings.get("debug.configure")
  if configure ~= nil then
    assert(type(configure) == "function", "debug.configure must be a function")
    configure(dap)
  end
end

return M
