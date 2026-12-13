describe("Markdown rendering policy", function()
  local file, limit, original, buf
  local api = vim.api
  local lines = { "intro", "", "# Example", "", "- [x] done  ", "", "```lua", "return true", "```" }
  local function edit(bytes)
    vim.g.big_file_size = bytes
    vim.cmd.edit({ args = { file }, bang = true })
    buf = api.nvim_get_current_buf()
    assert.equals("markdown", vim.bo.filetype)
    return require("render-markdown").get(buf)
  end

  before_each(function()
    original, limit = api.nvim_get_current_buf(), vim.g.big_file_size
    file = vim.fn.tempname() .. ".md"
    vim.fn.writefile(lines, file)
  end)

  after_each(function()
    vim.g.big_file_size = limit
    api.nvim_set_current_buf(original)
    if buf and api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    vim.fn.delete(file)
  end)

  it("skips initial large files and keeps hard breaks intact when rendering resumes", function()
    assert.is_false(edit(32))
    assert.is_true(vim.b.big_file)
    assert.is_true(edit(1024))
    local render = require("render-markdown")
    render.buf_disable()
    render.buf_enable()
    assert.is_false(vim.bo.modified)
    assert.same(lines, api.nvim_buf_get_lines(buf, 0, -1, false))
    assert.same(lines, vim.fn.readfile(file))
  end)

  it("rechecks an attached buffer on reread without undoing a manual disable", function()
    assert.is_true(edit(1024))
    local first = buf
    assert.is_false(edit(32))
    assert.equals(first, buf)
    assert.is_true(edit(1024))
    require("render-markdown").buf_disable()
    assert.is_false(edit(32))
    assert.is_false(edit(1024))
  end)
end)
