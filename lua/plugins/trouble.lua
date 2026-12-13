-- lua/plugins/trouble.lua
--
-- trouble.nvim — a much better quickfix/diagnostics panel.
-- Lists LSP diagnostics, references, definitions, todo-comments, the
-- quickfix and loclist, etc. in a single navigable window.

return {
  "abhi-k9/trouble.nvim",
  cmd = "Trouble",
  keys = {
    -- stylua: ignore start
    { "<leader>xx", "<cmd>Trouble diagnostics toggle<cr>",                            desc = "Diagnostics" },
    { "<leader>xX", "<cmd>Trouble diagnostics toggle filter.buf=0<cr>",               desc = "Buffer diagnostics" },
    { "<leader>xs", "<cmd>Trouble symbols toggle focus=false<cr>",                    desc = "Symbols (LSP)" },
    { "<leader>xl", "<cmd>Trouble lsp toggle focus=false win.position=right<cr>",     desc = "LSP references, definitions and implementations" },
    { "<leader>xL", "<cmd>Trouble loclist toggle<cr>",                                desc = "Location list" },
    { "<leader>xq", "<cmd>Trouble qflist toggle<cr>",                                 desc = "Quickfix list" },
    -- stylua: ignore end
  },
  -- Lazy's keys table loads the plugin before the callback runs. Install
  -- these here so ordinary quickfix jumps never need to open a panel.
  init = function()
    local function map(lhs, command, action, desc)
      -- Replace only the stock Neovim jump. A local spec may already have
      -- installed its own Lazy mapping before init runs.
      local existing = vim.fn.maparg(lhs, "n", false, true)
      if existing.lhs and existing.desc ~= ":" .. command then return end
      vim.keymap.set("n", lhs, function()
        local trouble = package.loaded.trouble
        if trouble and trouble.is_open() then
          trouble[action]({ jump = true })
          return
        end
        -- Empty lists and end-of-list jumps are informational.
        local ok, err = pcall(vim.cmd[command], { count = vim.v.count1 })
        if not ok then vim.notify(err, vim.log.levels.INFO) end
      end, { desc = desc })
    end
    map("[q", "cprevious", "prev", "Previous trouble/quickfix item")
    map("]q", "cnext", "next", "Next trouble/quickfix item")
  end,
  -- Gutter icons come from vim.diagnostic's sign config (lsp.lua). The
  -- preview keeps trouble's default: the main editor window, with an
  -- ephemeral buffer that stays out of :ls.
  opts = {
    -- References are a list workflow: keep even a single result visible.
    modes = { lsp_references = { auto_jump = false } },
    auto_close = true, -- close the panel when its list becomes empty
    focus = true, -- jump cursor into the panel when it opens
    -- Keep Trouble's native ? binding; these aliases open the same live help.
    keys = { ["<F1>"] = "help", ["g?"] = "help" },
  },
}
