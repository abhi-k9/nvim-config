-- <leader>cf runs Conform on the buffer or selection. <leader>lf requests
-- LSP formatting directly. Use :ConformInfo to see the active formatters.
-- Set editing.format_on_save = true in local.lua or local.json to opt in.
-- A custom Conform save callback takes precedence over the policy below.

-- A copied npm launcher can remain executable after Node is removed.
local function has_node()
  return vim.fn.executable("node") == 1
end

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
      -- Keep the default here. Passing it to format() would override the
      -- per-filetype preference for unlisted filetypes below.
      default_format_opts = { lsp_format = "fallback" },

      -- Run available tools in order. stop_after_first selects the first
      -- available alternative. Project overrides live in tools.formatters.
      formatters_by_ft = require("config.tooling").formatters({
        lua = { "stylua" },
        -- Conform calls this formatter clang_format. Mason installs the
        -- clang-format binary. Both the binary and clangd read .clang-format.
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
        -- For unlisted filetypes, prefer an attached LSP formatter. Otherwise
        -- trim whitespace. The built-in trim_whitespace is always available,
        -- so the usual "fallback" policy would never reach the server.
        ["_"] = { "trim_whitespace", lsp_format = "prefer" },
      }),

      formatters = {
        prettierd = { condition = has_node },
        prettier = { condition = has_node },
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
            local found = vim.fs.find(".editorconfig", { path = ctx.dirname, upward = true })
            return found[1] and {} or { "-ci" }
          end,
        },
      },
    },
  },
}
