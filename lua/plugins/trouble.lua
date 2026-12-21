-- Trouble displays diagnostics, symbols, references and quickfix results.
-- [q and ]q follow an open Trouble panel or use Neovim's quickfix list.

return {
  "abhi-k9/trouble.nvim",
  cmd = "Trouble",
  keys = {
    -- stylua: ignore start
    { "<leader>xf", function() require("config.diagnostic_filter")() end, desc = "Filter Trouble diagnostics" },
    { "<leader>xx", "<cmd>Trouble diagnostics toggle<cr>",                            desc = "Diagnostics" },
    { "<leader>xX", "<cmd>Trouble diagnostics toggle filter.buf=0<cr>",               desc = "Buffer diagnostics" },
    { "<leader>xs", "<cmd>Trouble symbols toggle focus=false<cr>",                    desc = "Symbols (LSP)" },
    { "<leader>xl", "<cmd>Trouble lsp toggle focus=false win.position=right<cr>",     desc = "LSP references, definitions and implementations" },
    { "<leader>xL", "<cmd>Trouble loclist toggle<cr>",                                desc = "Location list" },
    { "<leader>xq", "<cmd>Trouble qflist toggle<cr>",                                 desc = "Quickfix list" },
    -- stylua: ignore end
  },
  -- Register jumps in init. A Lazy key would load Trouble even for a
  -- regular quickfix jump.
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
  -- Diagnostic signs come from lua/plugins/lsp.lua.
  opts = {
    -- Keep a single reference visible for inspection.
    modes = {
      lsp_references = { auto_jump = false },
      -- setqflist() bypasses QuickFixCmdPost. Keep the built-in
      -- triggers and follow :copen. Location lists already follow BufEnter.
      qflist = {
        events = {
          "QuickFixCmdPost",
          { event = "TextChanged", main = true },
          "BufReadPost quickfix",
        },
      },
    },
    auto_close = true, -- close the panel when its list becomes empty
    focus = true, -- jump cursor into the panel when it opens
    -- F1 and g? open the same help as Trouble's native ? key.
    keys = { ["<F1>"] = "help", ["g?"] = "help" },
  },
}
