-- lua/plugins/lsp.lua
--
-- LSP: language-server config + Mason (the package manager that installs
-- LSP servers, formatters, linters, and DAP adapters for you).
--
-- Architecture:
--   * mason.nvim          – installs binaries (e.g. `lua-language-server`)
--   * mason-lspconfig     – bridges Mason's package names to lspconfig's
--                           server names so a server you install via Mason
--                           is auto-configured and enabled
--   * nvim-lspconfig      – the configs themselves; we use the modern
--                           `vim.lsp.config()` API for per-server tweaks

return {
  -- -------------------------------------------------------------------------
  -- mason.nvim — UI-driven installer. Run `:Mason` to manage.
  -- -------------------------------------------------------------------------
  {
    "mason-org/mason.nvim",
    cmd = "Mason",
    -- Before Mason can install anything: on Windows, make sure `tar` is
    -- Windows' own bsdtar (see util.windows_tar_shim for the failure).
    config = function(_, opts)
      require("config.util").windows_tar_shim()
      require("mason").setup(opts)
    end,
    keys = { { "<leader>cm", "<cmd>Mason<cr>", desc = "Mason" } },
    build = function(plugin)
      if not require("config.tooling").mason_download_ready() then return end
      -- Lazy runs function builds before loading the plugin on a fresh install.
      -- Use its configured setup (including the Windows tar shim) to register :MasonUpdate.
      require("lazy").load({ plugins = { plugin.name } })
      vim.cmd.MasonUpdate()
    end,
    opts = {
      ui = {
        icons = {
          -- stylua: ignore start
          package_installed   = "✓",
          package_pending     = "➜",
          package_uninstalled = "✗",
          -- stylua: ignore end
        },
      },
    },
  },

  -- -------------------------------------------------------------------------
  -- mason-lspconfig — auto-installs/registers LSP servers listed below.
  -- mason-lspconfig 2.x dropped `automatic_installation` and `handlers`
  -- entirely; the new behaviour is: `ensure_installed` drives installation,
  -- and `automatic_enable = true` (the default) calls vim.lsp.enable() on
  -- every installed server. Per-server tweaks go through vim.lsp.config()
  -- in the nvim-lspconfig spec below.
  -- -------------------------------------------------------------------------
  {
    "mason-org/mason-lspconfig.nvim",
    -- FileType as well: a buffer that never touches a file (`:enew`, then
    -- `:set ft=lua`, or a scratch buffer a plugin creates) fires neither
    -- BufReadPre nor BufNewFile, so the LSP stack would never load for it.
    -- lazy.nvim replays the triggering FileType after loading, which is
    -- what vim.lsp.enable() attaches on.
    event = { "BufReadPre", "BufNewFile", "FileType" },
    -- Configure overrides and completion capabilities BEFORE setup() can
    -- automatically enable installed servers. vim.lsp.enable() immediately
    -- activates existing buffers, so configuring after it is too late for
    -- the first client. Keep the dependency one-way to avoid a cycle.
    dependencies = { "mason-org/mason.nvim", "neovim/nvim-lspconfig" },
    opts = {
      -- stylua is installed by Mason for conform (formatting.lua), but it
      -- ALSO has an lspconfig server definition, so automatic_enable was
      -- starting it as a second language server on every Lua buffer — a
      -- duplicate formatter that bypassed conform's per-file condition.
      automatic_enable = { exclude = { "stylua" } },
      -- Selected servers are installed automatically when prerequisites
      -- are available, then enabled when usable (config.tooling gates both).
      -- Remove languages you do not need through tools.servers.
      ensure_installed = require("config.tool_intent").option("servers", {
        "lua_ls", -- Lua
        "bashls", -- Bash
        "clangd", -- C / C++ / Objective-C
        "pyright", -- Python: types + completion (see pyright/ruff split below)
        "ruff", -- Python: lint diagnostics + import sorting (ruff LSP).
        -- Installed HERE (not via mason-tool-installer in
        -- formatting.lua, which lists the other formatters):
        -- ruff is BOTH an LSP and conform's Python formatter,
        -- and listing the same Mason package in two
        -- ensure_installed sets can collide on a fresh install
        -- ("Package is already installing"). One owner: this
        -- one. The one `ruff` binary serves the LSP here AND
        -- conform's ruff_format / ruff_organize_imports.
        "ts_ls", -- TypeScript / JavaScript (formerly tsserver)
        "rust_analyzer", -- Rust
        --"gopls",          -- Go
        "jsonls", -- JSON
        "yamlls", -- YAML
        "html",
        "cssls",
        "marksman", -- Markdown
        "taplo", -- TOML
      }),
    },
    config = function(_, opts)
      require("config.tool_intent").validate_installation("servers", opts)
      require("mason-lspconfig").setup(require("config.tooling").configure_servers(opts))
    end,
  },

  -- -------------------------------------------------------------------------
  -- nvim-lspconfig — the actual LSP setup.
  -- -------------------------------------------------------------------------
  {
    "neovim/nvim-lspconfig",
    -- FileType as well: a buffer that never touches a file (`:enew`, then
    -- `:set ft=lua`, or a scratch buffer a plugin creates) fires neither
    -- BufReadPre nor BufNewFile, so the LSP stack would never load for it.
    -- lazy.nvim replays the triggering FileType after loading, which is
    -- what vim.lsp.enable() attaches on.
    event = { "BufReadPre", "BufNewFile", "FileType" },
    dependencies = {
      "mason-org/mason.nvim",
      "saghen/blink.cmp", -- so completion capabilities are advertised to servers
    },
    config = function()
      -- We bind gr to references. Discover built-in gr<x> mappings by
      -- description so new defaults cannot add a timeout to gr and user
      -- mappings with the same prefix survive.
      for _, mode in ipairs({ "n", "x" }) do
        for _, m in ipairs(vim.api.nvim_get_keymap(mode)) do
          if m.lhs:match("^gr.") and (m.desc or ""):match("^vim%.lsp%.") then
            pcall(vim.keymap.del, mode, m.lhs, { lhs = true })
          end
        end
      end

      -- Diagnostic UI: gutter icons, inline virtual text, etc.
      vim.diagnostic.config({
        severity_sort = true,
        float = { source = "if_many" },
        underline = { severity = vim.diagnostic.severity.ERROR },
        -- Glyphs come from lua/config/icons.lua — shared with lualine and
        -- bufferline so all three surfaces always agree.
        signs = { text = require("config.icons").diagnostic_signs() },
        virtual_text = {
          spacing = 4,
          source = "if_many",
          prefix = "●",
        },
      })

      -- ---------------------------------------------------------------------
      -- Per-buffer keymaps + features when an LSP attaches.
      -- ---------------------------------------------------------------------
      require("config.lsp_bindings").setup()

      -- ---------------------------------------------------------------------
      -- Per-server overrides via the vim.lsp.config API.
      -- The defaults are good; tweak only servers that need it.
      -- Completion capabilities need no line here: blink.cmp's plugin file
      -- calls vim.lsp.config("*", …) itself (hence the blink dependency).
      -- ---------------------------------------------------------------------

      -- List overrides replace the entire upstream list. Keep filetypes
      -- detected here so :checkhealth vim.lsp does not flag unused compound
      -- names such as cpp.doxygen, markdown.mdx and yaml.docker-compose.
      vim.lsp.config("clangd", {
        filetypes = { "c", "cpp", "objc", "objcpp", "cuda" },
      })
      vim.lsp.config("marksman", {
        filetypes = { "markdown" },
      })

      vim.lsp.config("lua_ls", {
        settings = {
          Lua = {
            workspace = { checkThirdParty = false },
            telemetry = { enable = false },
            -- Recognize the `vim` global so we don't get spammed with
            -- "undefined global" warnings while editing this config.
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

      -- -----------------------------------------------------------------
      -- Python: pyright + ruff, with responsibilities split so they don't
      -- double up. Before ruff was added, pyright ran alone and ruff's lint
      -- rules (unused imports, undefined names, pyflakes/pycodestyle/…) never
      -- surfaced as diagnostics — pyright does TYPE checking, not linting, so
      -- a whole class of warnings was silently absent. Now:
      --
      --   * ruff    → lint diagnostics + organize-imports (its strengths)
      --   * pyright → type checking + completion + hover (its strengths)
      --
      -- The split avoids overlap: pyright's own import organizer is turned off
      -- (ruff owns import sorting, and two organizers fighting over the same
      -- edit is how you get flip-flopping on save), and ruff's hover is
      -- silenced in the LspAttach handler above (pyright's hover wins). ruff
      -- the LSP shares the SAME binary conform calls for ruff_format /
      -- ruff_organize_imports — installing it once (ensure_installed above)
      -- covers both roles.
      vim.lsp.config("pyright", {
        settings = {
          pyright = {
            -- Let ruff be the single source of truth for import order.
            disableOrganizeImports = require("config.tool_intent").python_policy().organize_imports
              ~= "pyright",
          },
          python = {
            analysis = {
              -- "basic" is the sane default: real type errors without the
              -- flood "strict" produces on most untyped code. Bump to
              -- "strict" in pyrightconfig.json at the project root, or use
              -- the explicit trusted overlays documented in customization.md.
              -- Project .nvim.lua execution is off by default (exrc=false).
              typeCheckingMode = require("config.tool_intent").python_policy().type_checking,
            },
          },
        },
      })

      vim.lsp.config("ruff", {
        -- init_options.settings is Ruff's editor-settings channel, with a
        -- supported subset of options rather than the entire pyproject schema.
        -- Leave it empty to follow the project's pyproject.toml / ruff.toml.
        -- Use Ruff's configurationPreference when deliberately combining
        -- editor settings and filesystem configuration.
        init_options = {
          settings = {},
        },
      })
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
