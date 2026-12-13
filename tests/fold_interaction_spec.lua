-- Drive the configured mappings against real folds. A replacement provider
-- must preserve manual ranges and preview navigation as well as fold depth.
describe("fold interactions", function()
  local api = vim.api
  local dir, viewdir, source, buf, original
  local lines = {
    "def test(x):",
    "    if x:",
    "        return 1",
    "    return 0",
    "",
    "a = 1",
    "b = 2",
    "",
    "c = 3",
    "d = 4",
  }

  local function keys(lhs)
    api.nvim_feedkeys(vim.keycode(lhs), "mx", false)
  end

  before_each(function()
    source, original = api.nvim_get_current_win(), api.nvim_get_current_buf()
    dir, viewdir = vim.fn.tempname(), vim.o.viewdir
    vim.fn.mkdir(dir .. "/views", "p")
    vim.o.viewdir = dir .. "/views"
    local path = dir .. "/nested.py"
    vim.fn.writefile(lines, path)
    api.nvim_cmd({ cmd = "edit", args = { path } }, {})
    buf = api.nvim_get_current_buf()
    -- Wait for provider output, without depending on its internal events.
    assert.is_true(
      vim.wait(3000, function()
        return vim.fn.foldlevel(1) == 1 and vim.fn.foldlevel(2) == 2
      end),
      "Missing Python header folds"
    )
    api.nvim_win_set_cursor(source, { 1, 0 })
  end)

  after_each(function()
    api.nvim_set_current_win(source)
    api.nvim_win_set_buf(source, original)
    if buf and api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    vim.o.viewdir = viewdir
    vim.fn.delete(dir, "rf")
  end)

  it("opens nested blocks and preserves foldlevel with both default open-all keys", function()
    local level = vim.wo.foldlevel
    assert.equals(-1, vim.fn.foldclosed(2))
    for _, lhs in ipairs({ "zR", "zr" }) do
      keys("zM")
      assert.equals(level, vim.wo.foldlevel)
      assert.equals(1, vim.fn.foldclosed(3))
      keys("zo")
      assert.equals(2, vim.fn.foldclosed(3))
      keys("zM")
      keys(lhs)
      assert.equals(-1, vim.fn.foldclosed(3), lhs)
      assert.equals(level, vim.wo.foldlevel, lhs)
    end
  end)

  it("accepts manual ranges from Ex and Visual mode alongside provider folds", function()
    vim.cmd("6,7fold")
    keys("9GVjzf")
    for _, row in ipairs({ 6, 9 }) do
      assert.equals(row, vim.fn.foldclosed(row))
      assert.equals(row + 1, vim.fn.foldclosedend(row))
    end
    assert.equals(2, vim.fn.foldlevel(2))
    assert.same(lines, api.nvim_buf_get_lines(buf, 0, -1, false))
  end)

  it("traces a nested preview back to the selected source line", function()
    keys("zM")
    keys("K")
    keys("<Tab>")
    local preview = api.nvim_get_current_win()
    assert.is_true(preview ~= source)
    keys("]f")
    keys("j")
    keys("<CR>")
    assert.equals(source, api.nvim_get_current_win())
    assert.equals(3, api.nvim_win_get_cursor(source)[1])
    assert.equals(-1, vim.fn.foldclosed(3))
    if api.nvim_win_is_valid(preview) then keys("q") end
  end)

  it("dismisses an outdated preview and restores source mappings after an edit", function()
    local quit = vim.fn.maparg("q", "n")
    keys("zM")
    keys("K")
    keys("<Tab>")
    local preview = api.nvim_get_current_win()
    assert.is_true(preview ~= source)
    api.nvim_buf_set_lines(buf, 2, 3, false, { "        return 2" })
    assert.is_true(vim.wait(1000, function()
      return not api.nvim_win_is_valid(preview)
    end))
    assert.equals(source, api.nvim_get_current_win())
    assert.equals(quit, vim.fn.maparg("q", "n"))
    assert.same({ 1, 0 }, api.nvim_win_get_cursor(source))
  end)

  it("peeks a nested fold and returns focus without opening the source fold", function()
    keys("zM")
    keys("K")
    assert.equals(source, api.nvim_get_current_win())
    keys("<Tab>")
    local preview = api.nvim_get_current_win()
    assert.is_true(api.nvim_win_get_config(preview).relative ~= "")
    local function header()
      return api.nvim_buf_get_lines(api.nvim_win_get_buf(preview), 0, 1, false)[1]
    end
    assert.equals(lines[1], header())
    keys("]f")
    assert.equals(lines[2], header())
    keys("[f")
    assert.equals(lines[1], header())
    assert.equals(preview, api.nvim_get_current_win())
    keys("q")
    assert.is_false(api.nvim_win_is_valid(preview))
    assert.equals(source, api.nvim_get_current_win())
    assert.equals(buf, api.nvim_get_current_buf())
    assert.equals(1, vim.fn.foldclosed(3))
    assert.same({ 1, 0 }, api.nvim_win_get_cursor(source))
  end)
end)
