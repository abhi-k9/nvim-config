-- nvim-dap speaks the Debug Adapter Protocol (DAP) to language-specific
-- adapters. This file defines the controls, debugger panels, inline values
-- and breakpoint storage. For launch settings, see config.dap. For the
-- configuration picker and F5 behavior, see config.dap_launch.

-- UI panels are shared by every DAP session, including child sessions.
-- Finishing one debuggee must not hide another live debuggee's controls.
local function other_live_session(dap, ending)
  local function live(session)
    if session ~= ending and not session.closed then return true end
    for _, child in pairs(session.children or {}) do
      if live(child) then return true end
    end
    return false
  end
  for _, session in pairs(dap.sessions()) do
    if live(session) then return true end
  end
  return false
end

-- Lazy loads the UI before its own key callbacks. A debugger lifecycle
-- callback can also run with the UI disabled or only partially initialized.
local function ui_action(name)
  local ui = package.loaded.dapui
  if type(ui) ~= "table" or type(ui[name]) ~= "function" then
    vim.notify(
      "DAP UI " .. name .. " unavailable. Check nvim-dap-ui in :Lazy.",
      vim.log.levels.WARN
    )
    return false
  end
  local ok, err = pcall(ui[name])
  if not ok then
    vim.notify("DAP UI " .. name .. " failed: " .. tostring(err), vim.log.levels.WARN)
  end
  return ok
end

-- Exit, termination and transport callbacks can all describe the same end.
-- A later callback must leave panels the user has since reopened alone.
local panel_generation = 0
local session_generation = setmetatable({}, { __mode = "k" })
local function owns_panels(session)
  if not session then return true end
  if session_generation[session] == nil then session_generation[session] = panel_generation end
  return session_generation[session] == panel_generation
end

local function close_ui_if_idle(dap, ending)
  if
    not owns_panels(ending)
    or vim.g.dap_autoclose_ui == false
    or other_live_session(dap, ending)
  then
    return
  end
  -- All sessions sharing these panels have finished. Their remaining replies
  -- and scheduled close callbacks belong to the layout we just closed.
  if package.loaded.dapui and ui_action("close") then panel_generation = panel_generation + 1 end
end

local function reuse_launch(action)
  require("config.dap_launch").cancel()
  require("dap")[action]()
end

local Settings = require("config.settings")

return {
  -- Keep controls on the core spec so they work with the optional UI disabled.
  {
    "mfussenegger/nvim-dap",
    cmd = { "DapLoadLaunchJSON" },
    dependencies = { "mason-org/mason.nvim" }, -- resolve its configured root before adapter defaults
    keys = {
      -- The persistence plugin checks project ownership before editing and
      -- rechecks the original target after each answer. Pass true to include
      -- a hit count without keeping a separate prompt loop in this config.
      {
        "<leader>db",
        function()
          require("persistent-breakpoints.api").toggle_breakpoint()
        end,
        desc = "Toggle breakpoint",
      },
      {
        "<leader>dB",
        function()
          require("persistent-breakpoints.api").set_conditional_breakpoint(true)
        end,
        desc = "Conditional breakpoint (condition / hit count)",
      },
      {
        "<leader>dP",
        function()
          require("persistent-breakpoints.api").set_log_point()
        end,
        desc = "Log point (no break, just print)",
      },
      {
        "<leader>dx",
        function()
          -- Populate once so the native fallback uses the same list even
          -- when optional Trouble activation fails.
          require("dap").list_breakpoints()
          if vim.fn.getqflist({ size = 0 }).size == 0 then
            vim.notify(
              "No breakpoints in DAP. Use <leader>dq to inspect the active profile.",
              vim.log.levels.INFO
            )
            return
          end
          if vim.fn.exists(":Trouble") == 2 then
            local ok, err = pcall(vim.cmd, "Trouble qflist open")
            if ok then return end
            vim.notify("Trouble failed; using quickfix: " .. tostring(err), vim.log.levels.WARN)
          end
          vim.cmd("copen")
        end,
        desc = "List live breakpoints",
      },
      {
        "<leader>dX",
        function()
          -- The plugin verifies both the live signs and the saved collection.
          -- Leave failure and rollback messages to the owner of that state.
          local api = require("persistent-breakpoints.api")
          if api.clear_all_breakpoints() then
            vim.notify(("All breakpoints cleared in profile %q"):format(api.active_profile()))
          end
        end,
        desc = "Clear breakpoints in the active profile",
      },
      -- stylua: ignore start
      { "<leader>dc", function() require("config.dap_launch").start() end, desc = "Continue / choose launch" },
      { "<leader>da", "<cmd>DapLaunch<cr>", desc = "Choose debug launch" },
      { "<leader>dI", "<cmd>DapLaunchInfo<cr>", desc = "Inspect debug launch settings" },
      { "<leader>dC", function() require("dap").run_to_cursor() end,    desc = "Run to cursor" },
      { "<leader>di", function() require("dap").step_into() end,        desc = "Step into" },
      { "<leader>do", function() require("dap").step_over() end,        desc = "Step over" },
      { "<leader>dO", function() require("dap").step_out() end,         desc = "Step out" },
      { "<leader>dr", function() require("dap").repl.toggle() end,      desc = "Toggle REPL" },
      { "<leader>dl", function() reuse_launch("run_last") end,          desc = "Run last" },
      -- stylua: ignore end
      {
        "<leader>dt",
        function()
          require("config.dap_launch").cancel()
          local dap = require("dap")
          -- Some adapters disconnect without sending an exit event. Capture
          -- the session selected by dap.terminate before its callback runs.
          local session = dap.session() or select(2, next(dap.sessions()))
          if not session then
            close_ui_if_idle(dap)
            return
          end
          dap.terminate({
            on_done = function()
              close_ui_if_idle(dap, session)
            end,
          })
        end,
        desc = "Terminate",
      },
      -- stylua: ignore start
      { "<leader>dk", function() require("dap").up() end,               desc = "Up (stack)" },
      { "<leader>dj", function() require("dap").down() end,             desc = "Down (stack)" },
      { "<leader>dL", "<cmd>DapLoadLaunchJSON<cr>",                      desc = "Validate launch.json" },
      -- stylua: ignore end
      -- Pause behavior is implemented in config.dap.setup().
      {
        "<leader>dp",
        function()
          require("dap").pause()
        end,
        desc = "Pause (first thread; no picker)",
      },
      {
        "<leader>dT",
        function()
          vim.g.dap_pause_pick_thread = not vim.g.dap_pause_pick_thread
          vim.notify(
            "DAP pause → "
              .. (
                vim.g.dap_pause_pick_thread and "PICK thread (per-thread granularity)"
                or "first thread (no picker)"
              )
          )
        end,
        desc = "Toggle pause thread-picker",
      },
      -- stylua: ignore start
      { "<leader>dg", function() require("dap").goto_() end,            desc = "Set next statement (jump exec to cursor)" },
      { "<leader>dR", function() reuse_launch("restart") end,           desc = "Restart session" },
      -- stylua: ignore end
      {
        "<leader>dE",
        function()
          require("dap").set_exception_breakpoints()
        end,
        desc = "Exception breakpoints (toggle filters)",
      },
      -- This preview uses nvim-dap's hover widget and works without dap-ui.
      -- Focus stays in the float for scrolling. q or Esc closes the preview.
      -- For expression evaluation in dap-ui, use <leader>de.
      {
        "<leader>dw",
        function()
          require("config.dap").hover()
        end,
        mode = { "n", "x" },
        desc = "Hover value (widgets float)",
      },
      -- Many terminals drop modifiers on function keys. Bind the plain keys
      -- here and keep stop, step out and restart on <leader>dt, dO and dR.
      -- stylua: ignore start
      { "<F5>",  function() require("config.dap_launch").start() end, desc = "Debug: continue / choose launch (F5)" },
      { "<F6>",  function() require("dap").pause() end,       desc = "Debug: pause (VS F6)" },
      { "<F9>",  function() require("persistent-breakpoints.api").toggle_breakpoint() end,
        desc = "Debug: toggle breakpoint (VS F9)" }, -- persistent variant, matches <leader>db
      -- stylua: ignore end
      -- stylua: ignore start
      { "<F10>", function() require("dap").step_over() end,   desc = "Debug: step over (VS F10)" },
      { "<F11>", function() require("dap").step_into() end,   desc = "Debug: step into (VS F11)" },
      -- stylua: ignore end
    },
    config = function()
      require("config.dap").setup()
      -- The initialize response precedes launch/attach and the first stop.
      -- Loading here also covers sessions started outside our F5 picker.
      require("dap").listeners.before.initialize.config_debug_views = function(_, err)
        if err then return end
        vim.api.nvim_exec_autocmds("User", { pattern = "ConfigDebugStart", modeline = false })
        return true -- nvim-dap removes a one-shot listener on success
      end
    end,
  },

  -- Show values from the current stack frame beside the code. Matching a
  -- variable to its source requires a Tree-sitter parser and a locals query.
  -- Load on ConfigDebugStart so the first stop can display values.
  {
    "abhi-k9/nvim-dap-virtual-text",
    event = "User ConfigDebugStart",
    dependencies = { "mfussenegger/nvim-dap" },
    cmd = {
      "DapVirtualTextInspect",
      "DapVirtualTextShowMember",
      "DapVirtualTextEnable",
      "DapVirtualTextDisable",
      "DapVirtualTextToggle",
      "DapVirtualTextForceRefresh",
    },
    -- Attach the key here so the plugin registers its command before use.
    keys = {
      { "<leader>dv", "<cmd>DapVirtualTextToggle<cr>", desc = "Toggle inline debug values" },
    },
    opts = {
      enabled = true,
      commented = false, -- don't prefix the value with the comment string
      virt_text_pos = "eol", -- end-of-line, so code columns don't shift
      all_frames = false, -- only the frame you're stopped in
      clear_on_continue = false,
    },
    config = function(_, opts)
      require("nvim-dap-virtual-text").setup(opts)
    end,
  },

  -- Install the panel listeners before the first launch or attach reply.
  -- The UI keys also work before a debug session starts.
  {
    "abhi-k9/nvim-dap-ui",
    branch = "master",
    event = "User ConfigDebugStart",
    dependencies = {
      "mfussenegger/nvim-dap",
      "nvim-neotest/nvim-nio", -- async IO required by the locked dap-ui
    },
    keys = {
      -- stylua: ignore start
      { "<leader>du", function() ui_action("toggle") end,             desc = "Toggle DAP UI" },
      { "<leader>de", function() ui_action("eval") end, mode = { "n", "x" }, desc = "Evaluate expression" },
      -- stylua: ignore end
      -- Exit handlers read this flag at event time, so toggling it affects
      -- the current session immediately.
      {
        "<leader>dU",
        function()
          local cur = vim.g.dap_autoclose_ui
          if cur == nil then cur = true end
          vim.g.dap_autoclose_ui = not cur
          vim.notify(
            "DAP UI on exit → "
              .. (vim.g.dap_autoclose_ui and "auto-close" or "stay open (inspect post-mortem)")
          )
        end,
        desc = "Toggle DAP UI auto-close on exit",
      },
    },
    opts = {
      controls = { enabled = true },
      restore_layout = true,
      floating = { border = "rounded" },
    },
    config = function(_, opts)
      local dap, dapui = require("dap"), require("dapui")
      dapui.setup(opts)

      -- Preserve any explicit preference. With auto-close disabled, the
      -- panels retain console output after exit. New variable requests still
      -- require a live session. Use <leader>du to close the panels manually.
      if vim.g.dap_autoclose_ui == nil then
        vim.g.dap_autoclose_ui = Settings.get("debug.auto_close_ui", true)
      end

      -- Adapter crashes and transport disconnects can close a session
      -- without an exited/terminated event. on_close may run inside a libuv
      -- callback, so defer UI work and recheck all sessions at that point.
      local function open_ui(session, err)
        -- nvim-dap invokes before.launch/attach on the adapter response.
        if err or session.closed then
          session_generation[session] = false
          return
        end
        if not owns_panels(session) then return end
        session.on_close.dapui_config = function()
          vim.schedule(function()
            close_ui_if_idle(dap, session)
          end)
        end
        if Settings.get("debug.auto_open_ui", true) ~= false then ui_action("open") end
      end
      dap.listeners.before.attach.dapui_config = open_ui
      dap.listeners.before.launch.dapui_config = open_ui
      local function ended(session)
        close_ui_if_idle(dap, session)
      end
      dap.listeners.before.event_terminated.dapui_config = ended
      dap.listeners.before.event_exited.dapui_config = ended
    end,
  },

  -- Keep profile actions on the persistence spec so they work before a
  -- source file opens. Let the plugin enforce workspace and debugger ownership.
  {
    "abhi-k9/persistent-breakpoints.nvim",
    event = "BufReadPost",
    keys = {
      { "<leader>ds", "<cmd>PBProfiles<cr>", desc = "Select or manage breakpoint profiles" },
      { "<leader>dS", "<cmd>PBProfilePrevious<cr>", desc = "Use previous breakpoint profile" },
      { "<leader>dD", "<cmd>PBProfileDefault<cr>", desc = "Use Default breakpoint profile" },
      { "<leader>dq", "<cmd>PBList<cr>", desc = "List saved breakpoints in the active profile" },
    },
    -- Recovery commands must also work before the first file is opened.
    cmd = {
      "PBProfiles",
      "PBProfileCurrent",
      "PBProfileInspect",
      "PBProfileCreate",
      "PBProfileSaveAs",
      "PBProfileSave",
      "PBProfileUse",
      "PBProfilePrevious",
      "PBProfileDefault",
      "PBProfileRename",
      "PBProfileDelete",
      "PBList",
      "PBDiff",
      "PBExport",
      "PBEdit",
      "PBRemoveUnresolved",
      "PBToggleBreakpoint",
      "PBSetConditionalBreakpoint",
      "PBSetLogPoint",
      "PBClearAllBreakpoints",
    },
    dependencies = { "mfussenegger/nvim-dap" },
    opts = {},
  },
}
