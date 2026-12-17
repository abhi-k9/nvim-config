-- Run through the host mappings in both Plenary and the native portable smoke test.
local api = vim.api
local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), "xt", false)
end

vim.cmd.tabnew()
local path = vim.fn.tempname() .. ".txt"
vim.fn.writefile({ "\tTARGETabcdefghij", "reset" }, path)
vim.cmd.edit({ args = { path }, magic = { file = false } })
local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
vim.bo[buf].tabstop = 8

local function check(mode, mapping, vcol, expected)
  local items = { { bufnr = buf, lnum = 1, col = 9, vcol = vcol, text = "one" } }
  if mode == "qflist" then
    vim.fn.setqflist(items, "r")
    vim.cmd("silent cc 1")
  else
    vim.fn.setloclist(win, items, "r")
    vim.cmd("silent ll 1")
  end
  local native = api.nvim_win_get_cursor(win)
  -- Move away so a no-op jump cannot pass by inheriting the native cursor.
  api.nvim_win_set_cursor(win, { 2, 0 })
  press(vim.g.mapleader .. mapping)
  assert(
    vim.wait(2000, function()
      return vim.bo.filetype == "trouble" and vim.fn.search("one", "cw") > 0
    end),
    mode .. " did not show the result"
  )
  press("<CR>")
  assert(vim.wait(2000, function()
    return api.nvim_get_current_win() == win
  end))
  assert(api.nvim_get_current_buf() == buf)
  local pos = api.nvim_win_get_cursor(win)
  assert(vim.deep_equal(pos, native), mode .. " disagrees with the native jump for vcol=" .. vcol)
  assert(api.nvim_get_current_line():sub(pos[2] + 1, pos[2] + #expected) == expected)
  require("trouble").close(mode)
end

for _, panel in ipairs({ { "qflist", "xq" }, { "loclist", "xL" } }) do
  check(panel[1], panel[2], 1, "TARGET")
  check(panel[1], panel[2], 0, "bcdefg")
end
vim.fn.setqflist({}, "f")
vim.cmd("tabclose!")
if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
vim.fn.delete(path)
