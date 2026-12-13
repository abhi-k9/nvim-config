-- Real ripgrep and real plugin commands. Keep project searches in this fixture.
describe("TODO search and navigation", function()
  local dir, buf, original, win
  local api = vim.api
  local function wait_for(fn)
    assert.is_true(vim.wait(5000, fn, 20))
  end

  before_each(function()
    original, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile(
      { "-- TODO: recorded at 10:20:30: UTC", "-- FIXME: second" },
      dir .. "/sample.lua"
    )
    vim.cmd.lcd({ args = { dir } })
    vim.cmd.edit("sample.lua")
    buf = api.nvim_get_current_buf()
    -- Tests start before VimEnter, when setup is scheduled.
    local ready = false
    vim.schedule(function()
      ready = true
    end)
    wait_for(function()
      return ready
    end)
  end)

  after_each(function()
    vim.cmd("silent! cclose")
    if api.nvim_win_is_valid(win) then
      api.nvim_set_current_win(win)
      vim.cmd("silent! lclose")
      vim.cmd("silent! only!")
      vim.cmd.lcd({ args = { vim.fn.getcwd(-1, -1) } })
      api.nvim_set_current_buf(original)
    end
    if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    vim.fn.delete(dir, "rf")
  end)

  it("keeps both source locations when a message contains a timestamp", function()
    vim.cmd.TodoQuickFix()
    wait_for(function()
      return vim.bo.buftype == "quickfix"
    end)
    local items = vim.fn.getqflist()
    assert.equals(2, #items)
    for row, item in ipairs(items) do
      assert.same({ buf, row, 4 }, { item.bufnr, item.lnum, item.col })
    end
    assert.matches("10:20:30: UTC", items[1].text)
  end)

  it("uses the invoking window and latest unnamed buffer snapshot for a location list", function()
    vim.cmd.enew()
    local scratch = api.nvim_get_current_buf()
    local line = "-- café TODO: first FIXME: last"
    api.nvim_buf_set_lines(scratch, 0, -1, false, { line })
    vim.cmd("vsplit")
    local other = api.nvim_get_current_win()
    api.nvim_set_current_win(win)
    vim.cmd("TodoLocList current_buffer_only=true keywords=TODO")
    vim.cmd("TodoLocList current_buffer_only=true keywords=FIXME")
    api.nvim_set_current_win(other)
    wait_for(function()
      return #vim.fn.getloclist(win) == 1
    end)
    local item = vim.fn.getloclist(win)[1]
    local col = line:find("FIXME", 1, true)
    assert.same({ scratch, 1, col }, { item.bufnr, item.lnum, item.col })
    assert.equals(other, api.nvim_get_current_win())
    assert.equals(0, #vim.fn.getloclist(other))
    assert.is_true(vim.bo[scratch].modified)
    assert.equals(line, api.nvim_buf_get_lines(scratch, 0, 1, false)[1])
    api.nvim_buf_delete(scratch, { force = true })
  end)

  it("jumps to comments and skips a Lua string containing a keyword", function()
    api.nvim_buf_set_lines(
      buf,
      0,
      -1,
      false,
      { "-- TODO: first", 'local text = "FIXME: example"', "-- BUG: third" }
    )
    vim.treesitter.start(buf, "lua")
    assert.is_truthy(vim.treesitter.get_parser(buf):parse()[1])
    api.nvim_win_set_cursor(0, { 1, 0 })
    vim.cmd.normal("]t")
    assert.same({ 3, 3 }, api.nvim_win_get_cursor(0))
    vim.cmd.normal("[t")
    assert.same({ 1, 3 }, api.nvim_win_get_cursor(0))
  end)
end)
