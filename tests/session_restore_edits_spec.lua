describe("restoring a session over a different project", function()
  local function check_restore(existing_file)
    local session = require("auto-session")
    local cwd = vim.fn.getcwd()
    local root = vim.fn.tempname()
    local first, second = root .. "/first", root .. "/second"
    vim.fn.mkdir(first, "p")
    vim.fn.mkdir(second, "p")
    local ok, err = pcall(function()
      vim.api.nvim_set_current_dir(first)
      for _, name in ipairs({ "one.txt", "two.txt" }) do
        vim.fn.writefile({ name }, first .. "/" .. name)
      end
      vim.cmd.edit("one.txt")
      vim.cmd.tabedit("two.txt")
      assert.is_true(session.save_session(first))
      vim.cmd.tabonly()
      vim.api.nvim_set_current_dir(second)
      local draft_path = second .. "/draft.txt"
      if existing_file then assert.equals(0, vim.fn.writefile({ "last saved" }, draft_path)) end
      vim.cmd.edit("draft.txt")
      local draft = vim.api.nvim_get_current_buf()
      vim.api.nvim_buf_set_lines(draft, 0, -1, false, { "still editing" })
      vim.cmd.enew()
      for _ = 1, 2 do
        assert.is_true(session.restore_session(first))
        local tabs = vim.api.nvim_list_tabpages()
        local names = {}
        for _, tab in ipairs(tabs) do
          local win = vim.api.nvim_tabpage_get_win(tab)
          names[#names + 1] =
            vim.fs.normalize(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win)))
        end
        assert.same(
          { vim.fs.normalize(first .. "/one.txt"), vim.fs.normalize(first .. "/two.txt") },
          names
        )
        assert.equals(tabs[2], vim.api.nvim_get_current_tabpage())
        assert.equals(vim.fs.normalize(first), vim.fs.normalize(vim.fn.getcwd()))
        assert.is_true(vim.api.nvim_buf_is_loaded(draft))
        assert.equals(
          vim.fs.normalize(draft_path),
          vim.fs.normalize(vim.api.nvim_buf_get_name(draft))
        )
        if existing_file then
          assert.same({ "last saved" }, vim.fn.readfile(draft_path))
        else
          assert.is_nil(vim.uv.fs_stat(draft_path))
        end
        assert.is_true(vim.bo[draft].modified)
        assert.same({ "still editing" }, vim.api.nvim_buf_get_lines(draft, 0, -1, false))
      end
    end)
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
    vim.api.nvim_set_current_dir(cwd)
    session.delete_session(first)
    vim.fn.delete(root, "rf")
    assert.is_true(ok, tostring(err))
  end

  it("keeps a hidden new file unsaved through repeated two-tab restores", function()
    check_restore(false)
  end)

  it(
    "preserves both the hidden edit and its last saved contents through repeated restores",
    function()
      check_restore(true)
    end
  )
end)

describe("restoring a session containing an edited file", function()
  it("does not silently confirm a write of the draft", function()
    local session = require("auto-session")
    local config = require("auto-session.config")
    local cwd, root = vim.fn.getcwd(-1, -1), vim.fn.tempname()
    local dir, autosave, confirm = config.root_dir, config.auto_save, vim.o.confirm
    local path, manual = vim.v.this_session, session.manually_named_session
    vim.fn.mkdir(root, "p")
    local ok, err = pcall(function()
      vim.api.nvim_set_current_dir(root)
      config.root_dir, config.auto_save, vim.o.confirm = root .. "/sessions/", false, true
      vim.fn.writefile({ "saved" }, "draft.txt")
      vim.cmd.edit("draft.txt")
      assert.is_true(session.save_session("Draft"))
      local buf = vim.api.nvim_get_current_buf()
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "local edit" })
      local writes = 0
      vim.api.nvim_create_autocmd("BufWritePre", {
        buffer = buf,
        callback = function()
          writes = writes + 1
        end,
      })
      session.restore_session("Draft")
      assert.equals(0, writes)
      assert.same({ "saved" }, vim.fn.readfile(root .. "/draft.txt"))
      assert.is_true(vim.bo[buf].modified)
      assert.same({ "local edit" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
      assert.is_true(vim.o.confirm)
    end)
    config.root_dir, config.auto_save, vim.o.confirm = dir, autosave, confirm
    vim.v.this_session, session.manually_named_session = path, manual
    vim.cmd("silent! %bwipeout!")
    vim.api.nvim_set_current_dir(cwd)
    vim.fn.delete(root, "rf")
    assert.is_true(ok, tostring(err))
  end)
end)
