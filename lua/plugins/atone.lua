-- <leader>u opens the current buffer's undo history, including branches
-- from earlier edits. Persistent undo can bring back entries across sessions.
-- Browse with j/k, preview with gd and press Enter to apply a state.
-- The plugin lists the remaining actions in its own help panel.

return {
  {
    "XXiaoA/atone.nvim",
    cmd = "Atone",
    keys = {
      { "<leader>u", "<cmd>Atone toggle<cr>", desc = "Undo tree (atone)" },
    },
    ---@module "atone"
    ---@type AtoneConfig
    opts = {
      -- Add F1 alongside Atone's own help bindings in both panes.
      keymaps = {
        tree = { help = { "?", "g?", "<F1>" } },
        auto_diff = { help = { "?", "g?", "<F1>" } },
        help = { quit_help = { "<C-c>", "q", "<Esc>" } },
      },
    },
    config = function(_, opts)
      require("atone").setup(opts)
      -- Atone sets up its own shortcuts after creating the scratch buffers.
      -- Wait until the centered preview is visible and claim q only if free.
      vim.api.nvim_create_autocmd("BufWinEnter", {
        group = require("config.util").augroup("atone_preview"),
        callback = function(ev)
          local bo = vim.bo[ev.buf]
          if bo.filetype ~= "atone" or bo.buftype ~= "nofile" then return end
          if
            vim.api.nvim_win_get_config(0).relative ~= "editor" or vim.fn.maparg("q", "n") ~= ""
          then
            return
          end
          local owner = require("config.mapping_owner").new(ev.buf)
          owner.set("n", "q", function()
            vim.cmd.close()
          end, "Close window")
          -- gd reuses this buffer. Release only our mapping on hide, even
          -- if the user rebound q while the preview was open.
          vim.api.nvim_create_autocmd("BufWinLeave", {
            buf = ev.buf,
            once = true,
            callback = function()
              owner.release()
            end,
          })
        end,
      })
    end,
  },
}
