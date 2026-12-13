describe("deferred big-file cleanup", function()
  local dir, path, buf, limit
  local function await_cleanup()
    assert.is_true(vim.wait(1000, function()
      return not vim.b[buf].big_file_stop_pending
    end, 1))
  end
  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    path = dir .. "/reread.lua"
    limit = vim.g.big_file_size
    vim.g.big_file_size = 50
  end)
  after_each(function()
    if buf and vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_delete(buf, { force = true })
    end
    vim.g.big_file_size = limit
    vim.fn.delete(dir, "rf")
  end)

  it("stops the runtime Lua highlighter before the first visible redraw", function()
    vim.fn.writefile({ "-- " .. string.rep("x", 100) }, path)
    vim.api.nvim_cmd({ cmd = "edit", args = { path } }, {})
    buf = vim.api.nvim_get_current_buf()
    assert.is_true(vim.b[buf].big_file)
    assert.is_nil(vim.treesitter.highlighter.active[buf])
    assert.equals("", vim.bo[buf].syntax)
    await_cleanup()
  end)

  it("keeps a fallback for a hidden buffer without BufWinEnter", function()
    vim.fn.writefile({ "-- " .. string.rep("x", 100) }, path)
    buf = vim.fn.bufadd(path)
    vim.fn.bufload(buf)
    assert.is_true(vim.b[buf].big_file)
    assert.same({}, vim.fn.win_findbuf(buf))
    await_cleanup()
    assert.is_nil(vim.treesitter.highlighter.active[buf])
    assert.equals("", vim.bo[buf].syntax)
  end)

  it("keeps highlighting disabled after another filetype change", function()
    vim.fn.writefile({ string.rep("a", 100) }, path)
    vim.api.nvim_cmd({ cmd = "edit", args = { path } }, {})
    buf = vim.api.nvim_get_current_buf()
    await_cleanup()
    vim.bo[buf].filetype = "markdown"
    await_cleanup()
    assert.is_nil(vim.treesitter.highlighter.active[buf])
    assert.equals("", vim.bo[buf].syntax)
  end)

  it("does not stop a new small-file highlighter after a rapid reread", function()
    vim.fn.writefile({ "local value = " .. string.rep("1", 100) }, path)
    vim.api.nvim_cmd({ cmd = "edit", args = { path } }, {})
    buf = vim.api.nvim_get_current_buf()
    assert.is_true(vim.b[buf].big_file)
    -- Both reads finish before the first read's scheduled stop executes.
    vim.fn.writefile({ "local value = 1" }, path)
    vim.cmd("edit!")
    assert.is_nil(vim.b[buf].big_file)
    vim.treesitter.start(buf, "lua")
    assert.is_not_nil(vim.treesitter.highlighter.active[buf])
    await_cleanup()
    assert.is_not_nil(vim.treesitter.highlighter.active[buf])
  end)
end)
