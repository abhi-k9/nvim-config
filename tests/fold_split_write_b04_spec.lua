describe("fold views shared by splits", function()
  it("keeps another window's write from changing the first window on idle", function()
    local dir, old_viewdir = vim.fn.tempname(), vim.o.viewdir
    vim.fn.mkdir(dir .. "/views", "p")
    vim.o.viewdir = dir .. "/views"
    local path = dir .. "/ranges.txt"
    vim.fn.writefile({ "1", "2", "3", "4", "5", "6", "7", "8", "9", "10" }, path)
    vim.api.nvim_cmd({ cmd = "edit", args = { path } }, {})
    local first, buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
    local second
    local ok, err = pcall(function()
      vim.wo.foldmethod = "manual"
      vim.cmd("2,4fold")
      vim.cmd("mkview")
      vim.cmd("edit!")
      vim.cmd("split")
      second = vim.api.nvim_get_current_win()
      vim.cmd("normal! zE")
      vim.cmd("6,9fold")
      vim.cmd("write")
      assert.equals(6, vim.fn.foldclosed(6))
      vim.api.nvim_set_current_win(first)
      assert.equals(2, vim.fn.foldclosed(2))
      vim.api.nvim_exec_autocmds("CursorHold", { group = "user_fold_persistence", buffer = buf })
      assert.equals(2, vim.fn.foldclosed(2))
      assert.equals(-1, vim.fn.foldclosed(6))
    end)
    if second and vim.api.nvim_win_is_valid(second) then vim.api.nvim_win_close(second, true) end
    vim.api.nvim_buf_delete(buf, { force = true })
    vim.o.viewdir = old_viewdir
    vim.fn.delete(dir, "rf")
    assert.is_true(ok, tostring(err))
  end)
end)
