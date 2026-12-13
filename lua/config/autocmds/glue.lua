-- lua/config/autocmds/glue.lua
--
-- Restore missing filetypes after loading a session.

local augroup = require("config.util").augroup

-- ---------------------------------------------------------------------------
-- Re-run filetype detection on session-restored buffers. Restored buffers
-- normally get `filetype` back through sessionoptions' `localoptions`;
-- this native SessionLoadPost handler (not a User event) is the fallback
-- for any buffer still without one. (The treesitter re-attach for
-- restored buffers lives with its FileType handler in plugins/treesitter.lua.)
-- :doautoall emits SessionLoadPost for every loaded buffer. Queue a single
-- pass over the final layout, even when a second restore arrives first.
-- ---------------------------------------------------------------------------
local rescue_pending = false
vim.api.nvim_create_autocmd("SessionLoadPost", {
  group = augroup("filetype_session_restore"),
  callback = function()
    if rescue_pending then return end
    rescue_pending = true
    vim.schedule(function()
      rescue_pending = false
      local is_file = require("config.util").is_file_buffer
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "" and is_file(buf) then
          vim.api.nvim_buf_call(buf, function()
            vim.cmd("filetype detect")
          end)
        end
      end
    end)
  end,
})
