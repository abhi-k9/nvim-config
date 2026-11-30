describe("deferred directory explorer", function()
  it("discards an open after focus moves to another split in the same tab", function()
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/origin", "p")
    vim.fn.mkdir(root .. "/other", "p")
    local command = package.loaded["neo-tree.command"]
    local opened_in
    package.loaded["neo-tree.command"] = {
      execute = function()
        opened_in = vim.api.nvim_get_current_win()
      end,
    }
    vim.cmd.tabnew()
    local other = vim.api.nvim_get_current_win()
    vim.cmd.lcd(vim.fn.fnameescape(root .. "/other"))
    vim.cmd.new()
    vim.cmd.lcd(vim.fn.fnameescape(root .. "/origin"))
    vim.api.nvim_buf_set_name(0, root .. "/origin")
    require("plugins.explorer").init()
    local schedule, pending = vim.schedule, {}
    local ok, err = xpcall(function()
      vim.schedule = function(callback)
        pending[#pending + 1] = callback
      end
      vim.api.nvim_exec_autocmds("BufEnter", { group = "user_neotree_dir", buffer = 0 })
      vim.schedule = schedule
      assert.equals(1, #pending)
      vim.api.nvim_set_current_win(other)
      pending[1]()
      assert.is_nil(opened_in)
      assert.equals(other, vim.api.nvim_get_current_win())
    end, debug.traceback)
    vim.schedule = schedule
    package.loaded["neo-tree.command"] = command
    vim.api.nvim_del_augroup_by_name("user_neotree_dir")
    vim.cmd("tabclose!")
    vim.fn.delete(root, "rf")
    assert.is_true(ok, tostring(err))
  end)
end)
