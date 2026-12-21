describe("explicit split and join", function()
  local api = vim.api
  local buf, old
  before_each(function()
    old = api.nvim_get_current_buf()
    buf = api.nvim_create_buf(true, false)
    api.nvim_set_current_buf(buf)
    vim.bo.expandtab = true
    vim.bo.shiftwidth = 2
  end)
  after_each(function()
    api.nvim_set_current_buf(old)
    api.nvim_buf_delete(buf, { force = true })
  end)
  local function prepare(ft, lines)
    vim.cmd("noautocmd setlocal filetype=" .. ft)
    api.nvim_buf_set_lines(0, 0, -1, false, lines)
    api.nvim_win_set_cursor(0, { 1, assert(lines[1]:find("[({]")) - 1 })
  end
  local function keys(input)
    -- Each feed is one user action, even though the spec runs in one Lua call.
    vim.bo.undolevels = vim.bo.undolevels
    api.nvim_feedkeys(input, "mx", false)
    return api.nvim_buf_get_lines(0, 0, -1, false)
  end

  for _, case in ipairs({
    { "cpp", 'foo(inner(a, b), "a,b")', { "foo(", "  inner(a, b),", '  "a,b"', ")" } },
    { "cpp", "Point p{1, 2};", { "Point p{", "  1,", "  2", "};" } },
    { "lua", "local t = {x, y}", { "local t = {", "  x,", "  y", "}" } },
    { "python", "def foo(x, y):", { "def foo(", "  x,", "  y", "):" } },
  }) do
    it("round trips " .. case[2], function()
      prepare(case[1], { case[2] })
      assert.same(case[3], keys("gS"))
      assert.same({ case[2] }, keys("gS"))
      assert.same(case[3], keys("u"))
      assert.equals("", vim.fn.maparg("gS", "s"))
    end)
  end

  it("accepts explicit bracket selections and leaves other selections alone", function()
    prepare("lua", { "f(a, b)" })
    assert.same({ "f(a, b)" }, keys("vi(gS"))
    assert.equals(4, #keys("0lva(gS"))
  end)

  it("declines template commas, comments, and large files", function()
    for _, lines in ipairs({ { "f(pair<int, int>{}, x)" }, { "f(", "  x, // note", "  y", ")" } }) do
      prepare("cpp", lines)
      assert.same(lines, keys("gS"))
    end
    prepare("lua", { "f(x, y)" })
    vim.b.big_file = true
    assert.same({ "f(x, y)" }, keys("gS"))
  end)
end)
