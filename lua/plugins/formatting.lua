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
-- Conform runs the tools it finds on PATH. The optional installers
-- in mason.lua also provide Ruff and Taplo through their LSP packages.
-- Rustfmt comes from the Rust toolchain.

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
    local opts = require("config.plugin_spec").options(plugin)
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
      if not require("config.util").is_tooling_buffer(buf) then return end
      local bo = vim.bo[buf]
      if bo.readonly or bo.binary or bo.filetype == "diff" or not bo.modifiable then return end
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
}
