local api = vim.api
local settings = require("config.settings")

describe("C++ indentation cost", function()
  local path, original, limit, get, indent, calls
  local ts = require("nvim-treesitter")
  local cpp = "v:lua.require'config.cpp_indent'.indentexpr()"
  local function write()
    vim.fn.writefile({ "int f() {", "return 1;", "}" }, path)
  end

  before_each(function()
    original, limit = api.nvim_get_current_tabpage(), vim.g.big_file_size
    path = vim.fn.tempname() .. ".cpp"
    write()
    vim.cmd.tabnew()
    get, indent = vim.treesitter.query.get, ts.indentexpr
    calls = 0
    vim.treesitter.query.get = function(lang, group, ...)
      if lang == "cpp" and group == "indents" then return {} end
      return get(lang, group, ...)
    end
    ts.indentexpr = function()
      calls = calls + 1
      return 6
    end
  end)

  after_each(function()
    vim.treesitter.query.get, ts.indentexpr = get, indent
    vim.g.big_file_size = limit
    settings.reset()
    if api.nvim_get_current_tabpage() ~= original then vim.cmd("tabclose!") end
    local buf = vim.fn.bufnr(path)
    if buf > 0 then api.nvim_buf_delete(buf, { force = true }) end
    vim.fn.delete(path)
  end)

  it("honors a custom threshold, opt-out and local expression across attachments", function()
    settings.configure({ editing = { cpp_cindent_from = 3 } })
    vim.cmd.edit(path)
    assert.equals(cpp, vim.bo.indentexpr)
    vim.cmd("normal! 2G==")
    assert.equals(0, calls)
    settings.configure({ editing = { cpp_cindent_from = false } })
    vim.cmd("normal! ==")
    assert.equals(1, calls)
    vim.bo.indentexpr = "7"
    api.nvim_exec_autocmds("FileType", { group = "user_treesitter" })
    assert.equals("7", vim.bo.indentexpr)
    vim.cmd("normal! ==")
    assert.equals(7, vim.fn.indent(2))
  end)

  it("keeps a hidden file independent and releases the expression on filetype changes", function()
    settings.configure({ editing = { cpp_cindent_from = 4 } })
    local buf = vim.fn.bufadd(path)
    vim.fn.bufload(buf)
    assert.same({}, vim.fn.win_findbuf(buf))
    assert.equals(cpp, vim.bo[buf].indentexpr)
    api.nvim_buf_set_lines(buf, -1, -1, false, { "// π" })
    api.nvim_buf_set_lines(0, 0, -1, false, { "int f() {", "return 1;", "}" })
    vim.bo.bufhidden = "wipe"
    vim.bo.filetype = "cpp"
    vim.cmd("normal! 2G==")
    assert.equals(1, calls)
    vim.cmd.vsplit()
    api.nvim_win_set_buf(0, buf)
    vim.cmd("normal! 2G==")
    assert.equals(1, calls)
    vim.cmd.file(path .. ".renamed")
    assert.equals(cpp, vim.bo.indentexpr)
    vim.bo.filetype = "text"
    assert.equals("", vim.bo.indentexpr)
    vim.bo.filetype = "cpp"
    assert.equals(cpp, vim.bo.indentexpr)
    api.nvim_buf_delete(buf, { force = true })
    assert.is_false(api.nvim_buf_is_valid(buf))
    vim.cmd("normal! ==")
    assert.equals(2, calls)
  end)

  it("respects byte protection on reread and reattaches after shrinking", function()
    vim.cmd.edit(path)
    assert.equals(cpp, vim.bo.indentexpr)
    vim.g.big_file_size = 64
    vim.fn.writefile({ string.rep("x", 65) }, path)
    vim.cmd("edit!")
    assert.is_true(vim.b.big_file)
    vim.cmd("normal! ==")
    assert.equals(0, calls)
    write()
    vim.cmd("edit!")
    assert.is_nil(vim.b.big_file)
    vim.cmd("normal! 2G==")
    assert.equals(1, calls)
  end)
end)

describe("C++ indentation at the default threshold", function()
  it("skips whole-tree indentation work only while the buffer is long", function()
    dofile("tests/fixtures/cpp_indent.lua")
  end)
end)
