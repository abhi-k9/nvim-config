describe("explorer render history", function()
  local api = vim.api
  local root, original, source, editor

  before_each(function()
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    vim.fn.writefile({ "original" }, root .. "/example.txt")
    original = api.nvim_get_current_tabpage()
    vim.cmd.tabedit(root .. "/example.txt")
    source, editor = api.nvim_get_current_buf(), api.nvim_get_current_win()
    vim.cmd("normal! A draft")
  end)

  after_each(function()
    vim.cmd("Neotree close")
    vim.cmd("tabclose!")
    api.nvim_set_current_tabpage(original)
    if api.nvim_buf_is_valid(source) then api.nvim_buf_delete(source, { force = true }) end
    vim.fn.delete(root, "rf")
  end)

  it("keeps redraws out of undo history without disturbing a modified file", function()
    local local_undo, global_undo = vim.bo[source].undolevels, vim.go.undolevels
    for _, name in ipairs({ "filesystem", "buffers", "filesystem" }) do
      require("neo-tree.command").execute({
        action = "show",
        source = name,
        position = "left",
        dir = root,
        reveal = false,
      })
      local tree
      assert.is_true(
        vim.wait(3000, function()
          for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
            local buf = api.nvim_win_get_buf(win)
            if vim.b[buf].neo_tree_source == name then
              local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
              if table.concat(lines, "\n"):find("example.txt", 1, true) then
                tree = buf
                return vim.bo[buf].undolevels == -1
              end
            end
          end
        end),
        name .. " redraw should disable undo in the generated tree"
      )
      assert.equals("neo-tree", vim.bo[tree].filetype)
      assert.equals(editor, api.nvim_get_current_win())
      assert.equals(source, api.nvim_get_current_buf())
      assert.equals(local_undo, vim.bo[source].undolevels)
      assert.equals(global_undo, vim.go.undolevels)
    end
    assert.is_true(vim.bo[source].modified)
    assert.equals("original draft", api.nvim_get_current_line())
    vim.cmd("silent undo")
    assert.equals("original", api.nvim_get_current_line())
    vim.cmd("silent redo")
    assert.equals("original draft", api.nvim_get_current_line())
    assert.same({ "original" }, vim.fn.readfile(root .. "/example.txt"))
  end)
end)
