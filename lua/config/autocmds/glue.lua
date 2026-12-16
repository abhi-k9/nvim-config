-- A session normally restores filetypes through the localoptions setting.
-- Retry detection only for loaded files that still lack a filetype.

local augroup = require("config.util").augroup

-- :doautoall can fire SessionLoadPost once per buffer. Schedule a single
-- pass over the final layout. The FileType handlers in plugins/treesitter.lua
-- take care of highlighting when detection succeeds.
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
