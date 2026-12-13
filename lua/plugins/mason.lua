-- Mason owns provisioning. Both installers check their final requirements
-- against each other before scheduling any work. Keep a single installer
-- for each package to avoid competing builds on a fresh installation.
return {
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

  {
    "mason-org/mason-lspconfig.nvim",
    -- FileType also covers scratch buffers that never read a file.
    event = { "BufReadPre", "BufNewFile", "FileType" },
    -- Configure overrides and completion capabilities BEFORE setup() can
    -- automatically enable installed servers. vim.lsp.enable() immediately
    -- activates existing buffers, so configuring after it is too late for
    -- the first client. Keep the dependency one-way to avoid a cycle.
    dependencies = { "mason-org/mason.nvim", "neovim/nvim-lspconfig" },
    opts = {
      -- StyLua belongs to Conform. Enabling its server as well would
      -- bypass the formatter's per-file checks.
      automatic_enable = { exclude = { "stylua" } },
      -- Selected servers are installed automatically when prerequisites
      -- are available, then enabled when usable (config.tooling gates both).
      -- Remove languages you do not need through tools.servers.
      ensure_installed = require("config.tool_intent").option("servers", {
        "lua_ls", -- Lua
        "bashls", -- Bash
        "clangd", -- C / C++ / Objective-C
        "pyright", -- Python types and completion
        "ruff", -- Python diagnostics, formatting and import sorting
        "ts_ls", -- TypeScript / JavaScript (formerly tsserver)
        "rust_analyzer", -- Rust
        "jsonls", -- JSON
        "yamlls", -- YAML
        "html",
        "cssls",
        "marksman", -- Markdown
        "taplo", -- TOML server and formatter
      }),
    },
    config = function(_, opts)
      require("config.tool_intent").validate_installation("servers", opts)
      require("mason-lspconfig").setup(require("config.tooling").configure_servers(opts))
    end,
  },

  {
    "abhi-k9/mason-tool-installer.nvim",
    dependencies = { "mason-org/mason.nvim" },
    -- Eager by design. Empty editor starts need the deferred VimEnter
    -- check even when no formatter or debugger has been loaded.
    opts = {
      ensure_installed = require("config.tool_intent").option("packages", {
        "stylua", -- Lua
        "clang-format", -- C / C++ (dash — this is the Mason package name)
        "shfmt", -- Bash / sh
        "shellcheck", -- Used by bashls for shell diagnostics.
        "prettierd",
        -- Adapters are configured separately in config.dap.
        "debugpy",
        "codelldb",
        "cpptools",
        "bash-debug-adapter",
      }),
      -- We already supply Mason names. Skip alias lookups so checking
      -- packages never pulls in the LSP bridge before its own trigger.
      integrations = {
        -- stylua: ignore start
        ["mason-lspconfig"] = false,
        ["mason-null-ls"]   = false,
        ["mason-nvim-dap"]  = false,
        -- stylua: ignore end
      },
      -- stylua: ignore start
      run_on_start = true, -- queue installs once on startup
      auto_update  = false, -- don't silently update tools under you
      -- stylua: ignore end
    },
    config = function(_, opts)
      local intent = require("config.tool_intent")
      local tools = require("config.tooling")
      local server_only = intent.validate_installation("packages", opts)
      local installer = require("mason-tool-installer")
      local entries = {}
      for i, item in ipairs(opts.ensure_installed) do
        local entry = type(item) == "string" and { item } or vim.tbl_extend("force", {}, item)
        local package, pin = intent.package(entry)
        server_only[package] = nil
        entry[1], entry.version = package, pin
        -- Mason owns refresh, aliases, locations and version decisions. Keep
        -- intent (also used by health and offline checks) separate from readiness.
        local check = entry.install_condition
        local ready = tools.install_supported
        if check then
          ready = function(name)
            local allowed = check(name)
            vim.validate("install_condition result", allowed, "boolean")
            if not allowed then return false end
            return tools.install_supported(name)
          end
        end
        if installer.supports_install_condition then
          entry.install_condition = ready
        else
          -- Before :Lazy restore an older installer rejects unknown fields.
          -- It must still enforce prerequisites, even for explicit updates.
          entry.install_condition = nil
          entry.condition = function()
            return intent.enabled(item) and ready(package)
          end
        end
        entries[i] = entry
      end
      opts = vim.tbl_extend("force", opts, { ensure_installed = entries })
      if #entries == 0 or not tools.mason_download_ready() then opts.run_on_start = false end
      -- Clean considers every unlisted global package disposable. Protect
      -- the remaining server names even when their installation is disabled.
      -- Only mason-lspconfig may install these. Use a callback so a checkout
      -- awaiting its first :Lazy restore can still evaluate the condition.
      for name in pairs(server_only) do
        table.insert(opts.ensure_installed, {
          name,
          condition = function()
            return false
          end,
        })
      end
      installer.setup(opts)
    end,
  },
}
