local settings = require("config.settings")
local M = {}

-- The pinned indenter collects captures across the whole syntax tree after
-- an edit. At 5,000 lines even a single new line can visit 8,000 captures.
-- Decide at indent time so edits, undo and reloads need no extra observers.
function M.indentexpr()
  local first = settings.limit("editing.cpp_cindent_from", 5000, 1)
  if vim.b.big_file or (first and vim.api.nvim_buf_line_count(0) >= first) then
    return vim.fn.cindent(vim.v.lnum)
  end
  return require("nvim-treesitter").indentexpr()
end

return M
