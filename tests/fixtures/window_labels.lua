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

-- Exercise native inline layout on the bundled Lua parser. A normal Flash
-- search paints after a hit, while Treesitter shows both range boundaries.
vim.bo.filetype = "lua"
api.nvim_buf_set_lines(0, 0, -1, false, { "local needle_value = 42" })
local function line(win)
  local pos, cells = vim.fn.win_screenpos(win), {}
  for col = pos[2], pos[2] + api.nvim_win_get_width(win) - 1 do
    cells[#cells + 1] = vim.fn.screenstring(pos[1], col)
  end
  return table.concat(cells)
end
local syntax = require("flash.state").new({
  mode = "treesitter_search",
  pattern = "needle",
  matcher = function(win)
    return require("flash.plugins.treesitter").get_nodes(win, { 1, 6 })
  end,
})
vim.cmd.redraw()
for _, win in ipairs({ origin, target }) do
  local before, key = line(win):match("local (%a+)needle_value(%a) = 42")
  assert(key and before:find(key, 1, true), "missing inline range boundary")
  local match = syntax:find({ label = key })
  assert(match and match.win == win and match.node:type() == "identifier", "wrong inline target")
end
syntax:hide()
vim.cmd.redraw()
for _, win in ipairs({ origin, target }) do
  assert(line(win):find("local needle_value = 42", 1, true), "stale inline labels")
end
vim.cmd("tabclose!")
