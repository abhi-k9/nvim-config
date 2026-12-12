-- lua/plugins/formatting.lua
--
-- conform.nvim — runs external formatters (prettier, stylua, clang-format,
-- …) and falls back to LSP formatting when no external one is available.
-- We deliberately do NOT format-on-save by default: it's a foot-gun on
-- shared repos where everyone has slightly different formatter versions.
-- Use `<leader>lf` (LSP) or `<leader>cf` (conform) to format explicitly.
--
-- Opt in with editing.format_on_save = true in local.lua or local.json.
-- A custom Conform save callback takes precedence over the built-in policy.
--
-- INSTALLING THE FORMATTERS: conform only RUNS formatters; it never
-- installs them. mason-lspconfig (lsp.lua) installs LSP servers; the
-- second spec in this file (mason-tool-installer) installs the selected
-- non-server packages when their prerequisites are present. Ruff and Taplo
-- are owned by the LSP installer and also provide formatting; tools already
-- on PATH work without either installer. Where no configured external
-- formatter is available, `<leader>cf` uses LSP formatting if a client offers it.

-- A copied npm launcher can remain executable after Node is removed.
local function has_node()
  return vim.fn.executable("node") == 1
end

-- Keep the command available before the formatter loads. Registering it as a
-- lazy command would delete it when Conform loads, since Conform never defines it.
local function register_save_policy(plugin)
  local function enabled()
    return require("config.settings").boolean("editing.format_on_save", false)
  end

  local function custom_save()
    -- Check the merged options, including local plugin overrides. Resolving
    -- them only on opt-in or toggle keeps the default write path lazy.
    local opts = require("lazy.core.plugin").values(plugin, "opts", false)
    return opts.format_on_save ~= nil or opts.format_after_save ~= nil
  end

  local function blocked(buf)
    if vim.g.disable_autoformat then return "global" end
    if vim.b[buf].disable_autoformat then return "buffer" end
  end

  vim.api.nvim_create_user_command("FormatToggle", function(args)
    local scope = args.bang and vim.g or vim.b
    scope.disable_autoformat = not scope.disable_autoformat
    local action = (args.bang and "Global" or "Buffer")
      .. " pause "
      .. (scope.disable_autoformat and "set. " or "cleared. ")
    local pause = blocked(0)
    if custom_save() then
      vim.notify(action .. "Custom Conform options control formatting on save.")
    elseif not enabled() then
      vim.notify(action .. "Format-on-save is off. Set editing.format_on_save = true to opt in.")
    elseif pause then
      vim.notify(action .. "Format-on-save paused (" .. pause .. ").")
    else
      vim.notify(action .. "Format-on-save enabled for eligible files.")
    end
  end, { bang = true, desc = "Pause or resume format-on-save (buffer, ! for global)" })

  -- Resolve project policy at write time. A startup-only lazy event would
  -- miss the first save after moving from an opted-out project to an opted-in one.
  vim.api.nvim_create_autocmd("BufWritePre", {
    group = require("config.util").augroup("format_on_save"),
    desc = "Apply the configured save formatter once to ordinary files",
    callback = function(event)
      local buf = event.buf
      if not enabled() or blocked(buf) then return end
      local bo = vim.bo[buf]
      if
        bo.buftype ~= ""
        or bo.readonly
        or bo.binary
        or bo.filetype == "diff"
        or not bo.modifiable
        or vim.b[buf].big_file
      then
        return
      end
      -- Keep the first write of an unnamed draft eligible, while leaving
      -- provider-owned paths (for example, a diff view) alone.
      if
        vim.api.nvim_buf_get_name(buf) ~= "" and not require("config.util").is_file_buffer(buf)
      then
        return
      end
      local ok, err = pcall(function()
        if not custom_save() then
          require("conform").format({ bufnr = buf, async = false, timeout_ms = 500 })
        end
      end)
      if not ok then
        vim.notify("Saving without formatting. " .. tostring(err), vim.log.levels.WARN)
      end
    end,
  })
end

return {
  {
    "stevearc/conform.nvim",
    cmd = { "ConformInfo" },
    init = register_save_policy,
    keys = {
      {
        "<leader>cf",
        function()
          -- Conform infers ranges only in v and V. A rectangle would
          -- silently format the entire buffer. Leave it selected for retry.
          if vim.fn.mode() == "\22" then
            vim.notify(
              "Block formatting unavailable. Use V for lines or v for text.",
              vim.log.levels.WARN
            )
            return
          end
          -- Finish the explicit operation before returning to editing. The
          -- locked async LSP fallback can outlive its buffer-local listener.
          require("conform").format({ async = false })
        end,
        mode = { "n", "x" },
        desc = "Format buffer/selection",
      },
      { "<leader>cF", "<cmd>ConformInfo<cr>", desc = "Conform info" },
    },
    opts = {
      -- LSP formatting when a filetype has no formatter available. Set
      -- here rather than in each format() call: an explicit lsp_format
      -- in the call would override the per-filetype one on `_` below.
      default_format_opts = { lsp_format = "fallback" },

      -- ------------------------------------------------------------------
      -- formatters_by_ft: list of formatters to run for each filetype, in
      -- order. Conform skips ones that aren't installed; see `:Mason` ->
      -- "Formatter", or rely on the mason-tool-installer spec below.
      -- ------------------------------------------------------------------
      formatters_by_ft = require("config.tooling").formatters({
        lua = { "stylua" },
        -- C / C++: conform's formatter name is `clang_format` (underscore);
        -- the Mason PACKAGE is `clang-format` (dash — see the installer
        -- spec below). clang-format auto-discovers your project-root
        -- .clang-format, so `<leader>cf` follows the same style as
        -- `<leader>lf` (clangd drives clang-format under the hood).
        -- stylua: ignore start
        c          = { "clang_format" },
        cpp        = { "clang_format" },
        python     = require("config.tooling").python_formatters(), -- ruff is faster than black+isort
        javascript = { "prettierd", "prettier", stop_after_first = true },
        typescript = { "prettierd", "prettier", stop_after_first = true },
        -- stylua: ignore end
        javascriptreact = { "prettierd", "prettier", stop_after_first = true },
        typescriptreact = { "prettierd", "prettier", stop_after_first = true },
        -- stylua: ignore start
        json       = { "prettierd", "prettier", stop_after_first = true },
        jsonc      = { "prettierd", "prettier", stop_after_first = true },
        yaml       = { "prettierd", "prettier", stop_after_first = true },
        markdown   = { "prettierd", "prettier", stop_after_first = true },
        html       = { "prettierd", "prettier", stop_after_first = true },
        css        = { "prettierd", "prettier", stop_after_first = true },
        go         = { "goimports", "gofmt" },
        rust       = { "rustfmt", lsp_format = "fallback" }, -- rustfmt ships with rustup, not Mason
        sh         = { "shfmt" },
        bash       = { "shfmt" },
        toml       = { "taplo" },
        -- stylua: ignore end
        -- Fallback for any other filetype: LSP formatting when a client
        -- offers it (cssls for scss/less, clangd for objc/cuda), else
        -- whitespace trimming — e.g. Scheme and Windows batch (.bat/.cmd),
        -- for which this config selects no external formatter.
        -- "prefer", not the default "fallback": trim_whitespace is always
        -- available, so "fallback" would never reach the LSP.
        ["_"] = { "trim_whitespace", lsp_format = "prefer" },
      }),

      -- Formatter-specific tweaks.
      formatters = {
        prettierd = { condition = has_node },
        prettier = { condition = has_node },
        -- Visual-selection formatting (<leader>cf in x mode): conform's
        -- built-in passes the offset of the selection's LAST character as
        -- --range-end, but stylua only reformats statements that end BEFORE
        -- range-end, so a linewise selection would never cover its own last
        -- statement. Same arguments as conform's built-in, end offset + 1.
        stylua = {
          range_args = function(_, ctx)
            local s, e = require("conform.util").get_offsets_from_range(ctx.buf, ctx.range)
            return {
              "--search-parent-directories",
              "--stdin-filepath",
              "$FILENAME",
              "--range-start",
              tostring(s),
              "--range-end",
              tostring(e + 1),
              "-",
            }
          end,
        },
        -- Indent switch cases, unless the project has an .editorconfig:
        -- shfmt ignores EditorConfig as soon as it gets a formatting flag.
        -- (conform itself adds `-i <shiftwidth>` only without one.)
        shfmt = {
          prepend_args = function(_, ctx)
            local found = vim.fs.find(".editorconfig", { path = ctx.dirname, upward = true })
            return found[1] and {} or { "-ci" }
          end,
        },
      },
    },
  },

  -- =========================================================================
  -- mason-tool-installer — installs the formatters conform needs, plus
  -- shellcheck and the debug adapters, queuing installs once on startup.
  --
  -- Only the tools for the languages actually in use are listed:
  --   stylua        → Lua
  --   clang-format  → C / C++   (Mason package name uses a DASH; conform
  --                              references it as `clang_format`)
  --   shfmt         → Bash / sh
  --   shellcheck    → Bash / sh diagnostics (bashls calls it; see below)
  --   prettierd     → JS/TS/JSON/YAML/Markdown/HTML/CSS
  --   debugpy, codelldb, cpptools, bash-debug-adapter → the DAP adapters
  --                 lua/config/dap.lua registers (python, codelldb, cppdbg,
  --                 bashdb)
  --
  -- clang-format and debugpy come from PyPI, so Mason needs Python 3 for
  -- them (:checkhealth config reports it).
  --
  -- ruff (Python) and taplo (TOML) are DELIBERATELY absent here — they're
  -- installed by mason-lspconfig in lsp.lua as language servers, and the
  -- same binary is the formatter conform calls (ruff_format /
  -- ruff_organize_imports, taplo). Single owner avoids the fresh-install
  -- "already installing" race; see the ruff note in ensure_installed below.
  --
  -- Deliberately NOT listed:
  --   rustfmt    — ships with the rustup toolchain and is found on PATH;
  --                a second Mason copy would just shadow it.
  --   scheme     — no Scheme formatter is selected; these files use the
  --                fallback above unless a user-supplied LSP formats them.
  --   batch      — likewise no selected formatter for Windows .bat/.cmd.
  --   js-debug-adapter, delve — not selected by this config. Add their Mason
  --                packages and register adapters in lua/config/dap.lua when
  --                needed, checking the packages' current runtime/build
  --                requirements first. Prerequisite gating covers only the
  --                known packages in config/tooling.lua, not arbitrary additions.
  --
  -- Keep every package here out of mason-lspconfig's ensure_installed list
  -- in lsp.lua: two installers queuing the same package on a fresh install
  -- race ("Package is already installing").
  -- =========================================================================
  {
    "WhoIsSethDaniel/mason-tool-installer.nvim",
    dependencies = { "mason-org/mason.nvim" },
    -- NO lazy trigger here on purpose → loads eagerly (this config's
    -- default, since no event/cmd/keys is set). mason-tool-installer fires
    -- its install from a VimEnter autocmd registered in its OWN plugin/
    -- file. If we lazy-load it on VeryLazy (or any event that lands after
    -- VimEnter), the plugin is sourced AFTER VimEnter has already fired,
    -- so that autocmd registers too late and never runs — setup() stores
    -- the list but nothing ever installs it. Eager loading sources the plugin
    -- before VimEnter, so the hook fires. You can always trigger it by
    -- hand with :MasonToolsInstall / :MasonToolsUpdate regardless.
    opts = {
      ensure_installed = require("config.tool_intent").option("packages", {
        "stylua", -- Lua
        "clang-format", -- C / C++ (dash — this is the Mason package name)
        -- ruff is NOT listed here even though conform uses it (ruff_format /
        -- ruff_organize_imports above): it's installed once via
        -- mason-lspconfig in lua/plugins/lsp.lua, where it also runs as
        -- the Python LINT server. Listing the same Mason package in two
        -- ensure_installed sets can race on a fresh install ("Package is
        -- already installing"), so ruff has a single owner (the LSP spec) and
        -- conform simply calls the binary that install provides.
        "shfmt", -- Bash / sh
        -- ShellCheck supplies shell-lint diagnostics through bashls when
        -- found on PATH (Mason's bin directory is prepended there). Without
        -- it, that linting is unavailable even if bashls itself starts.
        "shellcheck",
        -- JS/TS/JSON/YAML/Markdown/HTML/CSS formatter (formatters_by_ft
        -- tries prettierd, then prettier). Without it those files fall
        -- back to LSP formatting, or none for YAML/Markdown.
        "prettierd",
        -- Debug adapters (Mason package names; lua/config/dap.lua points
        -- the adapters at their executable entry points; Windows native
        -- adapter images are selected instead of .cmd wrappers).
        "debugpy",
        "codelldb",
        "cpptools",
        "bash-debug-adapter",
      }),
      -- The list above uses MASON PACKAGE NAMES, so no name translation is
      -- needed. With the mason-lspconfig integration on (the default),
      -- setup() does pcall(require, "mason-lspconfig"), and lazy.nvim's
      -- require hook would turn that into a full plugin load at startup,
      -- defeating its BufReadPre trigger in lsp.lua (~30 ms of an ~80 ms
      -- startup, measured with --startuptime). The other two integrations
      -- belong to plugins this config doesn't install.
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
      require("config.tool_intent").validate_installation("packages", opts)
      opts = vim.deepcopy(opts)
      local supported = false
      local integrations = opts.integrations or {}
      local canonical_names = integrations["mason-lspconfig"] == false
        and integrations["mason-null-ls"] == false
        and integrations["mason-nvim-dap"] == false
      for i, item in ipairs(opts.ensure_installed) do
        local entry = type(item) == "string" and { item } or item
        local package, pin = require("config.tool_intent").package(entry)
        entry[1], entry.version = package, pin
        local condition = entry.condition
        local enabled = require("config.tool_intent").enabled(entry)
        -- Startup needs one eligible package. The installer checks each
        -- individual condition after refreshing its registry.
        if opts.run_on_start ~= false and enabled and not supported then
          supported = require("config.tooling").install_supported(package)
        end
        entry.condition = function()
          local selected = condition == nil
            or condition == true
            or type(condition) == "function" and condition() == true
          if not selected then return false end
          if canonical_names then
            return require("config.tooling").installer_needs_check(package, pin)
          end
          return require("config.tooling").install_supported(package)
        end
        opts.ensure_installed[i] = entry
      end
      if not supported then opts.run_on_start = false end
      require("mason-tool-installer").setup(opts)
    end,
  },
}
