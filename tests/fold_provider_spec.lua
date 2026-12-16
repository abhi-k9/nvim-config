describe("standalone fold providers", function()
  local api = vim.api
  local original, buf, path

  after_each(function()
    api.nvim_set_current_buf(original)
    if buf and api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    vim.fn.delete(path)
  end)

  it(
    "falls back to Tree-sitter and finds new folds after an edit without external promises",
    function()
      original = api.nvim_get_current_buf()
      path = vim.fn.tempname() .. ".lua"
      -- Flat indentation makes the syntax provider distinguishable from indent.
      vim.fn.writefile({ "local function one()", "return 1", "end", "" }, path)
      api.nvim_cmd({ cmd = "edit", args = { path } }, {})
      buf = api.nvim_get_current_buf()
      assert.is_true(vim.wait(3000, function()
        return vim.fn.foldlevel(1) == 1
      end))

      api.nvim_buf_set_lines(buf, -1, -1, false, { "local function two()", "return 2", "end" })
      vim.cmd("silent write")
      assert.is_true(vim.wait(3000, function()
        return vim.fn.foldlevel(5) == 1
      end))
      api.nvim_win_set_cursor(0, { 1, 0 })
      api.nvim_feedkeys("zM", "mx", false)
      assert.equals(3, vim.fn.foldclosedend(1))
      vim.cmd("normal! zj")
      assert.equals(5, api.nvim_win_get_cursor(0)[1])
      assert.equals(7, vim.fn.foldclosedend(5))
      -- A leftover checkout in an upgrade profile must not mask a dependency.
      assert.is_nil(package.loaded.promise)
      assert.is_nil(package.loaded.async)
    end
  )
end)
