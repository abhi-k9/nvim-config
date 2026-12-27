-- Configure language servers here. config.lsp_bindings adds buffer mappings
-- when a client attaches. lua/plugins/mason.lua handles optional installation
-- and automatic activation once the settings below are in place.

-- Neovim records all server stderr as errors. Quiet only the default
-- command. Local server and Scoper commands replace it, and Scoper can
-- append its own log level to the inherited command.
local function default_clangd_cmd(scoper)
  if
    vim.env.CLANGD_FLAGS
    or require("config.settings").get("lsp.servers.clangd.cmd_env.CLANGD_FLAGS")
  then
    return
  end
  local lsp = vim.tbl_get(scoper or {}, "config", "lsp")
  if lsp and lsp.mode ~= "native" and lsp.mode ~= "disabled" then
    for _, args in ipairs({ lsp.clangd_args or {}, lsp.extra_args or {} }) do
      for _, arg in ipairs(args) do
        if arg:match("^%-%-?log=") or arg:match("^%-%-?log$") then return end
      end
    end
  end
  return { "clangd", "--log=error" }
end

return {
  {
    "neovim/nvim-lspconfig",
    -- Scratch buffers can get a filetype without reading or creating a file.
    -- Lazy replays FileType after loading so enabled servers can attach.
    event = require("config.plugin_spec").lsp_events(),
    dependencies = {
      "saghen/blink.cmp", -- so completion capabilities are advertised to servers
    },
    config = function()
      -- gr opens references. Remove longer built-in LSP chords to avoid
      -- waiting for another key. Match the descriptions to preserve user maps.
      for _, mode in ipairs({ "n", "x" }) do
        for _, m in ipairs(vim.api.nvim_get_keymap(mode)) do
          if m.lhs:match("^gr.") and (m.desc or ""):match("^vim%.lsp%.") then
            pcall(vim.keymap.del, mode, m.lhs, { lhs = true })
          end
        end
      end

      -- Show all severities in the gutter and underline only errors.
      vim.diagnostic.config({
        severity_sort = true,
        float = { source = "if_many" },
        underline = { severity = vim.diagnostic.severity.ERROR },
        -- Share diagnostic symbols with the status line and buffer tabs.
        signs = { text = require("config.icons").diagnostic_signs() },
        virtual_text = {
          spacing = 4,
          source = "if_many",
          prefix = "●",
        },
      })

      -- Register attach handlers before any server starts.
      require("config.lsp_bindings").setup()

      -- The first FileType can come from a picker after a silent cwd change.
      -- Let Scoper finish switching projects before writing server options.
      -- A switch during reconfigure would detach the hooks being installed.
      local scoper = package.loaded.scoper
      if type(scoper) == "table" and scoper.snapshot then scoper.snapshot() end

      -- Blink already advertises completion support to all servers.
      -- A filetypes list replaces the upstream list. Keep only names this
      -- config detects so :checkhealth vim.lsp can flag genuine mismatches.
      vim.lsp.config("clangd", {
        cmd = default_clangd_cmd(scoper),
        filetypes = vim.list_extend({}, require("config.tool_intent").clangd_filetypes),
        -- A nil key in this config cannot remove nvim-lspconfig's merged
        -- extension. Neovim already negotiates general.positionEncodings.
        before_init = function(params)
          params.capabilities.offsetEncoding = nil
        end,
      })
      vim.lsp.config("marksman", {
        filetypes = { "markdown" },
      })

      vim.lsp.config("lua_ls", {
        settings = {
          Lua = {
            workspace = { checkThirdParty = false },
            telemetry = { enable = false },
            -- Recognize Neovim's global even before lazydev loads.
            diagnostics = { globals = { "vim" } },
            hint = { enable = true }, -- inlay hints
            completion = { callSnippet = "Replace" },
          },
        },
      })

      vim.lsp.config("yamlls", {
        filetypes = { "yaml" },
        settings = {
          yaml = {
            keyOrdering = false,
            schemas = {
              ["https://json.schemastore.org/github-workflow.json"] = ".github/workflows/*",
            },
          },
        },
      })

      -- With both Python servers enabled, Pyright handles types, completion
      -- and hover. Ruff handles linting and import sorting. config.tool_intent
      -- also handles single-server setups and lsp.python overrides. The binding
      -- and formatting modules use the same policy to avoid duplicate actions.
      local python = require("config.tool_intent").python_policy()
      vim.lsp.config("pyright", {
        settings = {
          pyright = {
            -- Allow only one import organizer to change the file.
            disableOrganizeImports = python.organize_imports ~= "pyright",
          },
          python = {
            analysis = {
              -- Set lsp.python.type_checking to "basic", "strict" or "off".
              -- Project-specific analysis settings can live in pyrightconfig.json.
              typeCheckingMode = python.type_checking,
            },
          },
        },
      })

      -- Group the markers so the nearest project wins, including hidden
      -- configs inside a larger repository.
      vim.lsp.config("tombi", {
        root_markers = { require("config.tool_intent").tombi_markers, ".git" },
        root_dir = function(buf, on_dir)
          -- vim.fs.root returns the marker's immediate parent. A project
          -- with .config/tombi.toml owns files outside .config as well.
          local root = vim.fs.root(buf, vim.lsp.config.tombi.root_markers)
          if
            root
            and vim.fs.basename(root) == ".config"
            and vim.uv.fs_stat(root .. "/tombi.toml")
          then
            root = vim.fs.dirname(root)
          end
          on_dir(root)
        end,
        -- Tombi 1.12 can miss early didChange events during a cold catalog
        -- download in didOpen, then format stale text. Use its local cache.
        cmd_env = { TOMBI_OFFLINE = "true" },
      })

      -- Ruff discovers project settings without init_options. Leave them
      -- to explicit overrides since an empty Lua settings table sends [].
      -- Resolve custom policies after shipped defaults and before Mason can
      -- enable the first client. False excludes activation in configure_servers.
      for name, override in pairs(require("config.settings").get("lsp.servers", {})) do
        if override ~= false then
          assert(type(override) == "table", "lsp.servers overrides must be tables or false")
          vim.lsp.config(name, override)
        end
      end
      -- Scoper loads eagerly, before this plugin. Capture the final user argv,
      -- environment and root provider before Mason enables the first client.
      local scoper_lsp = package.loaded["scoper.lsp"]
      if scoper_lsp and scoper_lsp.reconfigure then scoper_lsp.reconfigure() end
    end,
  },
}
