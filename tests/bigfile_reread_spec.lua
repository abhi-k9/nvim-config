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

  local function open_small()
    path = dir .. "/size.txt"
    vim.fn.writefile({ "small" }, path)
    vim.api.nvim_cmd({ cmd = "edit", args = { path } }, {})
    buf = vim.api.nvim_get_current_buf()
    vim.wo.spell, vim.wo.foldmethod = true, "marker"
    return vim.api.nvim_get_current_win()
  end

  local function reread(text)
    vim.fn.writefile({ text }, path)
    vim.cmd("edit!")
  end

  it("applies large-file limits to every split and restores each window on shrink", function()
    local first = open_small()
    vim.cmd.vsplit()
    local second = vim.api.nvim_get_current_win()
    local ok, err = pcall(function()
      vim.wo.spell, vim.wo.foldmethod = false, "marker"
      reread(string.rep("x", 90))
      vim.cmd("edit!")
      for _, win in ipairs({ first, second }) do
        assert.is_false(vim.wo[win].spell)
        assert.equals("manual", vim.wo[win].foldmethod)
      end
      -- Explicit overrides after the last read take precedence on shrink.
      vim.wo[second][0].foldmethod = "indent"
      reread("small again")
      assert.is_nil(vim.b[buf].big_file)
      assert.equals(second, vim.api.nvim_get_current_win())
      assert.is_true(vim.wo[first].spell)
      assert.equals("marker", vim.wo[first].foldmethod)
      assert.is_false(vim.wo[second].spell)
      assert.equals("indent", vim.wo[second].foldmethod)
    end)
    vim.api.nvim_win_close(second, true)
    assert.is_true(ok, tostring(err))
  end)

  it("restores options after shrinking a large file in a single window", function()
    open_small()
    reread(string.rep("a", 100))
    assert.is_false(vim.wo.spell)
    assert.equals("manual", vim.wo.foldmethod)
    reread("small")
    assert.is_true(vim.wo.spell)
    assert.equals("marker", vim.wo.foldmethod)
  end)

  it("restores a tab split made while the file was already large", function()
    open_small()
    reread(string.rep("x", 100))
    vim.cmd("tab split")
    local ok, err = pcall(function()
      assert.is_false(vim.wo.spell)
      assert.equals("manual", vim.wo.foldmethod)
      reread("small")
      assert.is_true(vim.wo.spell)
      assert.equals("marker", vim.wo.foldmethod)
    end)
    vim.cmd.tabclose()
    assert.is_true(ok, tostring(err))
  end)

  it("tracks inherited options in a split opened while large and reused after shrink", function()
    local api = vim.api
    local first = open_small()
    reread(string.rep("a", 100))
    vim.cmd.split()
    local split = api.nvim_get_current_win()
    local ok, err = pcall(function()
      assert.is_false(vim.wo.spell)
      assert.equals("manual", vim.wo.foldmethod)
      vim.cmd.enew()
      vim.wo.spell, vim.wo.foldmethod = false, "indent"
      vim.fn.writefile({ "small" }, path)
      api.nvim_win_call(first, function()
        vim.cmd("edit!")
      end)
      assert.is_false(vim.wo.spell)
      assert.equals("indent", vim.wo.foldmethod)
      api.nvim_win_set_buf(split, buf)
      assert.is_true(vim.wo.spell)
      assert.equals("marker", vim.wo.foldmethod)
    end)
    api.nvim_win_close(split, true)
    assert.is_true(ok, tostring(err))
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
