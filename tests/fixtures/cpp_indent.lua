-- CI ships Neovim's C parser. Use syntax shared with C++
-- to exercise the pinned indenter with a real, counted query.
local api, ts = vim.api, vim.treesitter
local language, get = ts.language.get_lang("cpp"), ts.query.get
local query = ts.query.parse("c", "(compound_statement) @indent.begin")
local scans = 0
ts.language.register("c", "cpp")
-- luacheck: ignore 122
ts.query.get = function(lang, group, ...)
  if lang ~= "c" or group ~= "indents" then return get(lang, group, ...) end
  return {
    captures = query.captures,
    iter_captures = function(_, ...)
      scans = scans + 1
      return query:iter_captures(...)
    end,
  }
end

local function exercise()
  vim.cmd.tabnew()
  vim.bo.bufhidden = "wipe"
  vim.bo.shiftwidth = 2
  vim.bo.expandtab = true
  local lines = { "int main() {", "return 0;", "}" }
  for i = 4, 4999 do
    lines[i] = "int value" .. i .. ";"
  end
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.bo.filetype = "cpp"
  assert(ts.highlighter.active[api.nvim_get_current_buf()])
  vim.cmd("normal! 2G==")
  assert(scans == 1 and vim.fn.indent(2) == 2)
  api.nvim_buf_set_lines(0, -1, -1, false, { "// boundary" })
  vim.cmd("normal! 2G==")
  assert(scans == 1 and vim.fn.indent(2) == 2, "expected native C++ indentation at 5,000 lines")
  assert(not vim.b.big_file and vim.bo.swapfile)
  api.nvim_feedkeys(vim.keycode("oanswer();<Esc>"), "nx", false)
  assert(vim.fn.getline(3) == "  answer();" and scans == 1)
  api.nvim_buf_set_lines(0, 4999, -1, false, {})
  vim.cmd("normal! 2G==")
  assert(scans == 2 and vim.fn.indent(2) == 2, "shrink did not restore the parser indenter")
end

local tab = api.nvim_get_current_tabpage()
local ok, err = xpcall(exercise, debug.traceback)
-- luacheck: ignore 122
ts.query.get = get
ts.language.register(language, "cpp")
if api.nvim_get_current_tabpage() ~= tab then vim.cmd("tabclose!") end
assert(ok, err)
