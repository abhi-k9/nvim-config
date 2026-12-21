-- <leader>cf runs Conform on the buffer or selection. <leader>lf requests
-- LSP formatting directly. Use :FormatInfo to inspect without loading Conform.
-- Set editing.format_on_save = true in local.lua or local.json to opt in.
-- A custom Conform save callback takes precedence over the policy below.

local policy = require("config.format_policy")

-- The config defines :FormatToggle. Register it in init so it works even
-- before Conform loads and survives Lazy removing its command stubs.
local function register_save_policy(plugin)
  local function enabled()
    return require("config.settings").boolean("editing.format_on_save", false)
  end

  local function custom_save()
    -- Check the merged options, including local plugin overrides. Resolving
    -- them only on opt-in or toggle keeps the default write path lazy.
    local opts = require("config.plugin_spec").options(plugin)
    return policy.custom_save(opts)
  end

  vim.api.nvim_create_user_command("FormatToggle", function(args)
    local scope = args.bang and vim.g or vim.b
    scope.disable_autoformat = not scope.disable_autoformat
    local action = (args.bang and "Global" or "Buffer")
      .. " pause "
      .. (scope.disable_autoformat and "set. " or "cleared. ")
    local pause = policy.paused(0)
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
      if not enabled() or policy.paused(buf) then return end
      if policy.exclusion(buf) then return end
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

-- Conform prepends these arguments to both whole-buffer and range commands.
-- Leave clang-format's own discovery intact until the user selects a file.
local function clang_args(_, ctx)
  local style = require("config.clang_policy").style(ctx.filename)
  return style and { "--style=file:" .. style } or {}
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
      -- Keep the default here. Passing it to format() would override the
      -- per-filetype preference for unlisted filetypes below.
      default_format_opts = { lsp_format = "fallback" },

      -- Run available tools in order. stop_after_first selects the first
      -- available alternative. Project overrides live in tools.formatters.
      formatters_by_ft = require("config.tooling").formatters({
        lua = { "stylua" },
        -- Conform calls this formatter clang_format. Mason installs the
        -- clang-format binary. Direct LSP formatting uses clangd's own style.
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
        toml       = { "tombi" },
        -- stylua: ignore end
        -- For unlisted filetypes, prefer an attached LSP formatter. Otherwise
        -- trim whitespace. The built-in trim_whitespace is always available,
        -- so the usual "fallback" policy would never reach the server.
        ["_"] = { "trim_whitespace", lsp_format = "prefer" },
      }),

      formatters = {
        clang_format = { prepend_args = clang_args },
        ["clang-format"] = { prepend_args = clang_args },
        prettierd = { condition = policy.has_node },
        prettier = { condition = policy.has_node },
        -- Use the same local schemas as the server. A cold schema download
        -- can exceed the format-on-save timeout.
        tombi = { cwd = policy.tombi_cwd, env = { TOMBI_OFFLINE = "true" } },
        -- Conform returns the last selected character's offset. StyLua uses
        -- an exclusive end offset, so add one to include the last statement.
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
        -- shfmt ignores EditorConfig when given formatting flags. Indent
        -- switch cases with -ci only when the project has no .editorconfig.
        shfmt = {
          prepend_args = function(_, ctx)
            return policy.editorconfig(ctx.dirname) and {} or { "-ci" }
          end,
        },
      },
    },
  },
}
