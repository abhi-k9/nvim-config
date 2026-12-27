-- The native smoke runner has a real grid. Check the labels drawn by the
-- pinned plugin and use the displayed key to select the other view.
local api = vim.api
vim.cmd.tabnew()
vim.bo.bufhidden = "wipe"
api.nvim_buf_set_lines(0, 0, -1, false, { "top", "needle here" })
local target = api.nvim_get_current_win()
vim.cmd.vsplit()
local origin = api.nvim_get_current_win()
local function cell(win)
  local pos = vim.fn.screenpos(win, 2, 7)
  assert(pos.row > 0, "search target is off screen")
  return vim.fn.screenstring(pos.row, pos.col)
end

require("lazy").load({ plugins = { "flash.nvim" } })
local defaults = require("flash.config").get()
assert(not defaults.modes.char.enabled, "expected native character motions")
assert(defaults.search.window_labels, "expected separate split labels by default")
-- Let Neovim lay out both status columns before looking up screen cells.
vim.cmd("redraw!")
local state = require("flash.state").new({ pattern = "needle" })
vim.cmd.redraw()
local first, second = cell(origin), cell(target)
assert(
  first:match("^%a$") and second:match("^%a$") and first ~= second,
  "expected two split labels"
)
state:jump(second)
state:hide()
vim.cmd.redraw()
assert(api.nvim_get_current_win() == target)
assert(vim.deep_equal({ 2, 0 }, api.nvim_win_get_cursor(target)))
assert(cell(origin) == " " and cell(target) == " ", "stale split label")
vim.cmd("tabclose!")
