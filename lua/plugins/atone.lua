-- lua/plugins/atone.lua
--
-- atone.nvim — modern undo-tree visualizer.
--
-- Pressing <leader>u opens a side pane showing the buffer's retained undo
-- *tree* (not just the linear history). Each node is a buffer state;
-- arrow / j / k walk between nodes, <CR> reverts the buffer to the node
-- under the cursor. A live diff pane shows what each node changed, with
-- treesitter-powered syntax highlighting and word-level inline diff.
--
-- With `undofile = true` the tree includes earlier sessions' edits.
--
-- Neovim ships a plain tree view (`:packadd nvim.undotree`, then
-- :Undotree). Atone adds the diff pane and node marks.
--
-- Default in-tree keymaps (set by the plugin once :Atone runs; see the
-- plugin README for the full table):
--   j / k         move between nodes
--   <CR>          revert buffer to the node under cursor
--   u / <C-r>     undo / redo one step in the attached buffer
--   gd            toggle a centred floating diff window
--   m / x         set / delete a node mark
--   '             jump to mark slot
--   s             open mark picker (fuzzy find)
--   q / <C-c>     close all atone panes

return {
  {
    "XXiaoA/atone.nvim",
    -- Lazy-load until first :Atone command or the <leader>u keymap.
    -- Plugin setup is deferred until the first command/key invocation.
    cmd = "Atone",
    keys = {
      { "<leader>u", "<cmd>Atone toggle<cr>", desc = "Undo tree (atone)" },
    },
    ---@module "atone"
    ---@type AtoneConfig
    opts = {
      -- Use the native help page in both tree and diff panes; keep its
      -- existing ? / g? bindings. No separate help renderer is needed.
      keymaps = {
        tree = { help = { "?", "g?", "<F1>" } },
        auto_diff = { help = { "?", "g?", "<F1>" } },
        help = { quit_help = { "<C-c>", "q", "<Esc>" } },
      },
    },
    config = function(_, opts)
      require("atone").setup(opts)
      -- Atone creates its scratch buffers before mapping the tree, side
      -- diff and help. Wait for display so those panes have first refusal.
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
