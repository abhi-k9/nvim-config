-- Scoper owns project scopes and the clangd compilation database integration.
-- Set scoper.lsp.mode in local settings to choose disabled, native, selected
-- or filtered behavior. Scoper resolves bare clangd at each managed launch,
-- including Windows Mason packages. Compiler trust belongs in lsp.query_drivers.
-- For the optional Neo-tree display, see config.scoper_explorer.

return {
  {
    "abhi-k9/scoper-lua",
    main = "scoper",
    commit = "0e687ab5826dfed5df59934f5743cd4538dc2fd6",
    -- Register :Scoper* commands at startup. Scoper defers heavier modules
    -- until it needs them.
    lazy = false,
    opts = function()
      local settings = require("config.settings")
      local opts = settings.get("scoper", {})
      -- Use the headless Neovim worker unless the user opts into a companion.
      if opts.executable == nil then opts.executable = false end
      opts.lsp = opts.lsp or {}
      -- The large-file guard blocks LSP before didOpen. Keep protected
      -- buffers out of Scoper's replacement checks even when hidden.
      local filter = opts.lsp.reattach_filter
      opts.lsp.reattach_filter = function(buf)
        return not vim.b[buf].big_file and (not filter or filter(buf))
      end
      -- Enable automatic filtering by default. Honor an explicit mode or
      -- legacy clangd flag. Compiler execution requires separate permission.
      if opts.lsp.mode == nil and opts.lsp.clangd == nil then opts.lsp.clangd = true end
      if opts.default_excludes == nil then
        opts.default_excludes = { "**/node_modules/**", "**/.git/**", "**/target/**" }
      end
      opts.project = opts.project or {}
      -- Resolve the default root when Scoper asks for it. The editor's
      -- project can change after this spec has loaded.
      local override = opts.project.root
      if override == nil then
        opts.project.root = settings.project_root
      elseif vim.fn.has("win32") == 0 then
        opts.project.root = function(cwd)
          return settings.scoper_root(override, cwd)
        end
      end
      return opts
    end,
  },
}
