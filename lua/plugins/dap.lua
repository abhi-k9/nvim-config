-- lua/plugins/dap.lua
--
-- Debug Adapter Protocol (DAP) — Neovim's debugger.
--
--   * nvim-dap       — the protocol implementation
--   * nvim-dap-ui    — the panels (variables, stack, breakpoints, …)
--
-- DAP itself is language-agnostic. To debug language X you also need an
-- "adapter" for X (e.g. debugpy for Python, codelldb for C/C++/Rust).
-- lua/config/dap.lua registers the adapters; Mason installs them
-- (mason-tool-installer's list in lua/plugins/formatting.lua).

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

-- Keep partial answers out of DAP. Input callbacks can also move to a
-- different buffer or line before the final prompt returns.
local function prompt_breakpoint(prompts)
  local buf, line = vim.api.nvim_get_current_buf(), vim.fn.line(".")
  local cancel, fields = string.char(27), {}
  for _, question in ipairs(prompts) do
    local answer = vim.fn.input({ prompt = question[2], cancelreturn = cancel })
    if answer == cancel then return end
    if vim.api.nvim_get_current_buf() ~= buf or vim.fn.line(".") ~= line then
      vim.notify("Breakpoint cancelled because the target changed", vim.log.levels.WARN)
      return
    end
    if answer ~= "" then fields[question[1]] = answer end
  end
  if next(fields) == nil then
    vim.notify("Breakpoint cancelled (no fields entered)")
    return
  end
  -- The persistence plugin checks the file and Run to Cursor state before
  -- changing signs, then saves the edit through the same path as F9.
  require("persistent-breakpoints.api").set_breakpoint(fields)
end

local Settings = require("config.settings")

return {
  -- -------------------------------------------------------------------------
  -- nvim-dap — core
  -- -------------------------------------------------------------------------
  {
    "mfussenegger/nvim-dap",
    cmd = { "DapLoadLaunchJSON" },
    dependencies = { "mason-org/mason.nvim" }, -- resolve its configured root before adapter defaults
    keys = {
      -- ---- Breakpoints ----------------------------------------------------
      -- Simple toggles go directly through the persistence fork. The custom
      -- prompts below accept a hit count and explain log-message interpolation.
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
          prompt_breakpoint({
            { "condition", "Condition (empty = none): " },
            { "hitCondition", "Hit count, e.g. 5 or >= 5 (empty = none): " },
          })
        end,
        desc = "Conditional breakpoint (condition / hit count)",
      },
      {
        "<leader>dP",
        function()
          prompt_breakpoint({ { "logMessage", "Log message ({expr} for variables): " } })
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
            vim.notify("No breakpoints set", vim.log.levels.INFO)
            return
          end
          if vim.fn.exists(":Trouble") == 2 then
            local ok, err = pcall(vim.cmd, "Trouble qflist open")
            if ok then return end
            vim.notify("Trouble failed; using quickfix: " .. tostring(err), vim.log.levels.WARN)
          end
          vim.cmd("copen")
        end,
        desc = "List breakpoints",
      },
      {
        "<leader>dX",
        function()
          -- Persist an explicit empty store, including unloaded files. Report
          -- success only after the fork verifies the write; failures retain data.
          if require("persistent-breakpoints.api").clear_all_breakpoints() then
            vim.notify("All breakpoints cleared")
          end
        end,
        desc = "Clear all breakpoints",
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
      { "<leader>dl", function() require("dap").run_last() end,         desc = "Run last" },
      -- stylua: ignore end
      {
        "<leader>dt",
        function()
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
      -- ---- Pause / flow ---------------------------------------------------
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
      { "<leader>dR", function() require("dap").restart() end,          desc = "Restart session" },
      -- stylua: ignore end
      {
        "<leader>dE",
        function()
          require("dap").set_exception_breakpoints()
        end,
        desc = "Exception breakpoints (toggle filters)",
      },
      -- ---- Inspect --------------------------------------------------------
      -- Lightweight hover on the symbol under the cursor (or the visual
      -- selection) in a small floating window, without opening the whole
      -- dap-ui. The locked widgets implementation focuses the new float so
      -- it can be scrolled; q/Esc closes only that preview. Complements <leader>de,
      -- which opens dapui.eval's expression float.
      {
        "<leader>dw",
        function()
          require("config.dap").hover()
        end,
        mode = { "n", "x" },
        desc = "Hover value (widgets float)",
      },
      -- ---- VS Code function keys (unmodified only) ------------------------
      -- Muscle memory for VS Code migrants, sitting alongside the <leader>d*
      -- chords. Only the UNMODIFIED F-keys are bound here for broad terminal
      -- compatibility. Modified keys such as Shift+F5 (stop), Shift+F11
      -- (step out) and Ctrl+Shift+F5 (restart) depend on terminal/multiplexer
      -- key encoding and forwarding; kitty is one supported protocol, not
      -- a universal requirement. Those actions stay on the portable
      -- <leader>dt / <leader>dO / <leader>dR chords instead.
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

  -- -------------------------------------------------------------------------
  -- nvim-dap-virtual-text — inline variable values shown as faded text at the
  -- end of each line while stopped. The closest analogue to Visual Studio's
  -- inline values (the grey "x = 5" VS paints after each statement). Reads the
  -- current stack frame's scopes and renders them in-buffer.
  --
  -- Loads at adapter initialization so the first stop has its listeners.
  -- It finds variables with Neovim's own treesitter and the parser's
  -- `locals` query (supplied by the runtime or query plugins); a
  -- buffer without a parser or that query just shows no inline values.
  -- -------------------------------------------------------------------------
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
    -- Toggle the end-of-line inline values on/off for when they get noisy
    -- (deep frames, long values). The :DapVirtualTextToggle command is
    -- registered by THIS plugin's setup(), so hanging the key off this spec
    -- guarantees the plugin is loaded before the command runs.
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

  -- -------------------------------------------------------------------------
  -- nvim-dap-ui — the debugger panels (scopes/variables, call stack,
  -- breakpoints, watches, REPL/console).
  --
  -- Adapter initialization installs the panel listeners before the first
  -- launch or attach reply. The keys can also open the UI before debugging.
  -- -------------------------------------------------------------------------
  {
    -- Fork includes the control lifecycle fix; revision lives in lazy-lock.json.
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
      -- Toggle whether the UI auto-closes when the debuggee exits (the
      -- vim.g.dap_autoclose_ui option documented in config below). Mirrors the
      -- <leader>dT pause-picker toggle pattern: a vim.g flag flipped with a
      -- notify. Takes effect immediately — the listeners read the flag at
      -- event time, so no session restart is needed.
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
      floating = { border = "rounded" },
    },
    config = function(_, opts)
      local dap, dapui = require("dap"), require("dapui")
      dapui.setup(opts)
      require("config.dap_ui_layout").attach(dapui)

      -- Auto-close the UI when the debuggee exits?
      --   true  (default) — close on terminate/exit for a clean session end.
      --   false           — leave panels + REPL visible to read console output
      --                     and any retained display. A closed session cannot
      --                     serve new variable queries. Close with <leader>du.
      -- Flip it at runtime with <leader>dU, or pin a preference in your own
      -- config BEFORE this plugin loads (e.g. `vim.g.dap_autoclose_ui = false`).
      -- We only seed the default when the user hasn't already set one, so a
      -- pre-set preference is never clobbered.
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

  -- -------------------------------------------------------------------------
  -- Maintained persistence fork: validated atomic stores, preserved legacy JSON,
  -- safe project ownership and DAP-aware restoration. See breakpoint-persistence.md.
  -- -------------------------------------------------------------------------
  {
    "abhi-k9/persistent-breakpoints.nvim",
    event = "BufReadPost",
    -- Recovery commands must also work before the first file is opened.
    cmd = {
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
