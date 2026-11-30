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
    vim.api.nvim_exec_autocmds("BufEnter", { group = "user_neotree_dir", buffer = 0 })
    vim.api.nvim_set_current_win(other)
    local drained = false
    vim.schedule(function()
      drained = true
    end)
    local completed = vim.wait(1000, function()
      return drained
    end)
    package.loaded["neo-tree.command"] = command
    vim.api.nvim_del_augroup_by_name("user_neotree_dir")
    vim.cmd("tabclose!")
    vim.fn.delete(root, "rf")
    assert.is_true(completed)
    assert.is_nil(opened_in)
  end)
end)
