-- lua/plugins/scoper.lua
--
-- Setup options:
--   lsp.mode          – disabled/native/selected/filtered integration policy
--   lsp.clangd        – legacy opt-in to automatic filtered-cache refresh
--   lsp.query_drivers – explicit trusted compiler paths (no auto-trust globs)
--   default_excludes  – seed every new scope, including a fresh project's default scope

return {
  {
    "abhi-k9/scoper-lua",
    main = "scoper",
    commit = "9772e1336485e842ef7e86aca56f2cdd8ad9a7f6",
    -- Loaded eagerly so :Scoper* commands are registered up front. The
    -- heavy modules inside scoper itself are still lazy-required on demand.
    lazy = false,
    opts = function()
      local settings = require("config.settings")
      local opts = settings.get("scoper", {})
      -- Use the headless Neovim worker unless the user opts into a companion.
      if opts.executable == nil then opts.executable = false end
      opts.lsp = opts.lsp or {}
      -- Preserve the shipped automatic-filtering behavior. An explicit mode
      -- or the legacy boolean wins; compiler execution trust is opt-in.
      if opts.lsp.mode == nil and opts.lsp.clangd == nil then opts.lsp.clangd = true end
      if opts.default_excludes == nil then
        opts.default_excludes = { "**/node_modules/**", "**/.git/**", "**/target/**" }
      end
      opts.project = opts.project or {}
      if opts.project.root == nil then
        opts.project.root = function()
          return settings.project_root()
        end
      end
      return opts
    end,
  },
}
