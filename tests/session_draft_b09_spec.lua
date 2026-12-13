describe("restoring a project over an unnamed draft", function()
  it("keeps the draft reachable after restoring a split and a tab with a missing file", function()
    local session = require("auto-session")
    local cwd, root = vim.fn.getcwd(), vim.fn.tempname()
    local project, other = root .. "/project", root .. "/other"
    vim.fn.mkdir(project, "p")
    vim.fn.mkdir(other, "p")
    local ok, err = xpcall(function()
      vim.api.nvim_set_current_dir(project)
      for _, file in ipairs({ "left", "right", "later-missing" }) do
        vim.fn.writefile({ file }, file)
      end
      -- The hidden file has no window in the saved layout. Only Scope's
      -- filename map can put it back into the first tab.
      local hidden = vim.fn.fnamemodify("hidden 日本 [x] 50%.txt", ":p")
      vim.fn.writefile({ "background" }, hidden)
      vim.cmd("edit " .. vim.fn.fnameescape(hidden))
      local old = vim.api.nvim_get_current_buf()
      vim.cmd.edit("left")
      vim.cmd.vsplit("right")
      vim.cmd.tabedit("later-missing")
      assert.is_true(session.save_session(project))
      vim.cmd.tabonly()
      vim.cmd("silent! %bwipeout!")
      assert.equals(0, vim.fn.delete(project .. "/later-missing"))
      vim.api.nvim_set_current_dir(other)
      local draft = vim.api.nvim_get_current_buf()
      vim.api.nvim_buf_set_lines(draft, 0, -1, false, { "still writing" })
      vim.cmd.edit("other.txt")
      assert.is_true(session.restore_session(project))
      local layout = {}
      for i, tab in ipairs(vim.api.nvim_list_tabpages()) do
        layout[i] = {}
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
          table.insert(
            layout[i],
            vim.fs.basename(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win)))
          )
        end
        table.sort(layout[i])
      end
      assert.same({ { "left", "right" }, { "later-missing" } }, layout)
      local scope, tabs = require("scope"), vim.api.nvim_list_tabpages()
      local restored = vim.fn.bufadd(hidden)
      assert.are_not.equal(old, restored)
      assert.is_true(vim.tbl_contains(scope.buffers(tabs[1]), restored))
      assert.is_false(vim.tbl_contains(scope.buffers(tabs[2]), restored))
      vim.fn.bufload(restored)
      assert.same({ "background" }, vim.api.nvim_buf_get_lines(restored, 0, -1, false))
      assert.is_false(vim.tbl_contains(scope.buffers(tabs[2]), restored))
      assert.equals(0, vim.fn.filereadable(project .. "/later-missing"))
      assert.same({ "left" }, vim.fn.readfile(project .. "/left"))
      assert.same({ "right" }, vim.fn.readfile(project .. "/right"))
      assert.is_true(vim.bo[draft].modified)
      assert.same({ "still writing" }, vim.api.nvim_buf_get_lines(draft, 0, -1, false))
      assert.is_true(vim.bo[draft].buflisted)
      assert.is_true(vim.tbl_contains(require("scope").buffers(), draft))
    end, debug.traceback)
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
    vim.api.nvim_set_current_dir(cwd)
    session.delete_session(project)
    vim.fn.delete(root, "rf")
    assert.is_true(ok, tostring(err))
  end)
end)
