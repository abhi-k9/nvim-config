describe("guide selection ownership", function()
  it("ignores an older picker reply after a newer guide command", function()
    local select, pick = vim.ui.select, nil
    vim.ui.select = function(items, _, cb)
      pick = function()
        cb(items[1])
      end
    end
    local before = vim.api.nvim_list_wins()
    local ok, err = pcall(function()
      vim.cmd.ConfigHelp()
      vim.cmd.ConfigHelp("images")
      local latest = vim.api.nvim_get_current_win()
      pick()
      assert.equals(latest, vim.api.nvim_get_current_win())
      assert.equals(#before + 1, #vim.api.nvim_list_wins())
    end)
    vim.ui.select = select
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if not vim.tbl_contains(before, win) then vim.api.nvim_win_close(win, true) end
    end
    assert.is_true(ok, tostring(err))
  end)
end)
