-- mason-lspconfig installs language servers from tools.servers.
-- mason-tool-installer installs tools.packages, including formatters and
-- debug adapters. config.tool_intent checks both lists for conflicts.
-- config.tooling checks which tools this machine can install or run.
return {
  {
    "mason-org/mason.nvim",
    cmd = "Mason",
    -- On Windows, prefer the system bsdtar so extraction works with
    -- drive-letter paths and Mason's archive flags.
    config = function(_, opts)
      require("config.windows_tar").prepare()
      -- Even a fully populated installation normally refreshes its registry.
      if vim.g.nvim_offline then
        opts = vim.tbl_deep_extend("force", {}, opts, { registry_cache = { refresh = false } })
      end
      require("mason").setup(opts)
    end,
    keys = { { "<leader>cm", "<cmd>Mason<cr>", desc = "Mason" } },
    build = function(plugin)
      if vim.g.nvim_offline or not require("config.tooling").mason_download_ready() then return end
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
    event = require("config.plugin_spec").lsp_events(),
    -- vim.lsp.enable() can start a client for an open buffer immediately.
    -- Load the LSP settings and completion capabilities before the bridge
    -- enables servers. Keep this dependency one-way to avoid a cycle.
    dependencies = { "mason-org/mason.nvim", "neovim/nvim-lspconfig" },
    opts = {
      -- Mason can activate any installed server, even with an empty install list.
      automatic_enable = {
        exclude = {
          "stylua", -- Conform owns formatting and its per-file checks.
          "taplo", -- An old installation would attach alongside Tombi.
        },
      },
      -- tools.servers controls automatic installation. To prevent activation
      -- of an already installed server, set its lsp.servers entry to false.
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
        "tombi", -- TOML server and formatter
      }),
    },
    config = function(_, opts)
      local _, aliases = require("config.tool_intent").validate_installation("servers", opts)
      -- Suppress installation only in the bridge's runtime copy. Existing
      -- servers still attach and health/seed checks still see the full list.
      local runtime = require("config.tooling").configure_servers(opts, aliases)
      if vim.g.nvim_offline then runtime.ensure_installed = {} end
      require("mason-lspconfig").setup(runtime)
    end,
  },

  {
    "abhi-k9/mason-tool-installer.nvim",
    dependencies = { "mason-org/mason.nvim" },
    -- Register the VimEnter check even when Neovim starts with no files.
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
      local wanted = intent.validate_installation("packages", opts)
      local server_only = vim.tbl_extend("force", {}, wanted)
      local installer = require("mason-tool-installer")
      local entries, node_cache = {}, {}
      for i, item in ipairs(opts.ensure_installed) do
        local entry = type(item) == "string" and { item } or vim.tbl_extend("force", {}, item)
        local package, pin = intent.package(entry)
        server_only[package] = nil
        entry[1], entry.version = package, pin
        -- The installer runs every gate on a merged job. A plain duplicate
        -- must not impose the latest release's Node floor on a version range.
        local range = wanted[package].range
        local requirement = range and { version_range = range } or entry
        local check = entry.install_condition
        local function ready(name)
          if check then
            local allowed = check(name)
            vim.validate("install_condition result", allowed, "boolean")
            if not allowed then return false end
          end
          return tools.install_supported(
            name,
            nil,
            installer.supports_install_condition and requirement,
            node_cache
          )
        end
        -- Keep this entry visible to health and offline checks even if
        -- missing prerequisites prevent installation today.
        if installer.supports_install_condition then
          entry.install_condition = ready
        else
          -- Until :Lazy restore updates older installers, use their supported
          -- condition hook to check prerequisites on explicit updates too.
          entry.install_condition = nil
          entry.condition = function()
            return intent.enabled(item) and ready(package)
          end
        end
        entries[i] = entry
      end
      opts = vim.tbl_extend("force", opts, { ensure_installed = entries })
      if vim.g.nvim_offline or #entries == 0 or not tools.mason_download_ready() then
        opts.run_on_start = false
      end
      -- The installer's clean command can remove unlisted packages. Keep
      -- server packages on its list with a false condition, so only
      -- mason-lspconfig installs them. Older installer versions expect a function.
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
