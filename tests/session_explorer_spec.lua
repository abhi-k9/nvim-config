describe("session explorer cleanup", function()
  local api = vim.api
  local session, config = require("auto-session"), require("auto-session.config")
  local root, original, first, second, previous, hook, cwd

  local function tree(tab)
    for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
      local buf = api.nvim_win_get_buf(win)
      if vim.bo[buf].filetype == "neo-tree" then return vim.b[buf].neo_tree_source, win end
    end
  end

  before_each(function()
    root = vim.fn.tempname()
    cwd = vim.fn.getcwd(-1, -1)
    vim.fn.mkdir(root .. "/sub", "p")
    for _, name in ipairs({ "one", "two" }) do
      vim.fn.writefile({ name }, root .. "/" .. name)
    end
    previous = {
      config.root_dir,
      vim.v.this_session,
      session.manually_named_session,
      config.pre_save_cmds,
      config.auto_save,
      vim.env.AUTOSESSION_UNIT_TESTING,
    }
    config.root_dir, config.auto_save = root .. "/sessions/", true
    api.nvim_set_current_dir(root)
    original = api.nvim_get_current_tabpage()
    vim.cmd.tabedit(root .. "/one")
    first = api.nvim_get_current_tabpage()
    vim.cmd("Neotree buffers right")
    vim.cmd.tabedit(root .. "/two")
    second = api.nvim_get_current_tabpage()
    require("neo-tree.command").execute({
      source = "filesystem",
      position = "left",
      dir = root .. "/sub",
      reveal = false,
    })
    assert.is_true(vim.wait(3000, function()
      return tree(first) == "buffers"
        and tree(second) == "filesystem"
        and vim.bo.filetype == "neo-tree"
    end))
  end)

  after_each(function()
    if hook then pcall(api.nvim_del_autocmd, hook) end
    hook = nil
    config.root_dir, vim.v.this_session, session.manually_named_session, config.pre_save_cmds, config.auto_save, vim.env.AUTOSESSION_UNIT_TESTING =
      unpack(previous, 1, 6)
    for _, tab in ipairs({ first, second }) do
      if api.nvim_tabpage_is_valid(tab) then
        api.nvim_set_current_tabpage(tab)
        vim.cmd("Neotree close")
      end
    end
    if api.nvim_tabpage_is_valid(original) then api.nvim_set_current_tabpage(original) end
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
    api.nvim_set_current_dir(cwd)
    vim.fn.delete(root, "rf")
  end)

  local function check_recovery()
    assert.is_true(vim.wait(3000, function()
      return tree(first) == "buffers"
        and tree(second) == "filesystem"
        and vim.bo.filetype == "neo-tree"
    end))
    local source, win = tree(second)
    assert.equals("filesystem", source)
    assert.equals(win, api.nvim_get_current_win())
    local state = require("neo-tree.sources.manager").get_state_for_window(win)
    assert.equals(vim.fs.normalize(root .. "/sub"), vim.fs.normalize(state.path))
  end

  it(
    "restores the focused tree and leaves the other tab usable after failed publication",
    function()
      local path = config.root_dir .. "Tree.vim"
      hook = api.nvim_create_autocmd("SessionWritePre", {
        once = true,
        callback = function()
          assert.equals(1, vim.fn.mkdir(path))
        end,
      })
      assert.is_false(session.save_session("Tree"))
      assert.equals(1, vim.fn.isdirectory(path))
      check_recovery()
    end
  )

  it("aborts a save and recovers both trees when a late pre-save hook throws", function()
    config.pre_save_cmds = vim.list_extend(vim.list_slice(config.pre_save_cmds), {
      function()
        error("cannot collect layout metadata")
      end,
    })
    local before = vim.v.this_session
    assert.is_false(session.save_session("Broken"))
    assert.equals(before, vim.v.this_session)
    assert.is_nil(vim.uv.fs_stat(config.root_dir .. "Broken.vim"))
    check_recovery()
  end)

  it("takes the snapshot before an actual autosave can discard panels", function()
    vim.env.AUTOSESSION_UNIT_TESTING = "1"
    local ran = false
    config.pre_save_cmds = vim.list_extend(vim.list_slice(config.pre_save_cmds), {
      function()
        ran = true
        return false
      end,
    })
    assert.is_false(session.auto_save_session())
    assert.is_true(ran)
    check_recovery()
  end)

  it("closes unrelated virtual panes without dropping the draft tab on a veto", function()
    vim.env.AUTOSESSION_UNIT_TESTING = "1"
    api.nvim_set_current_tabpage(original)
    vim.cmd.edit(root .. "/draft.txt")
    api.nvim_buf_set_lines(0, 0, -1, false, { "pending" })
    local draft = api.nvim_get_current_buf()
    local virtual = {}
    for _, kind in ipairs({ "nowrite", "acwrite" }) do
      vim.cmd.vnew()
      vim.bo.buftype = kind
      api.nvim_buf_set_name(0, "example://preview/" .. kind)
      virtual[#virtual + 1] = api.nvim_get_current_win()
    end
    api.nvim_set_current_tabpage(second)
    config.pre_save_cmds = vim.list_extend(vim.list_slice(config.pre_save_cmds), {
      function()
        return false
      end,
    })
    assert.is_false(session.auto_save_session())
    for _, win in ipairs(virtual) do
      assert.is_false(api.nvim_win_is_valid(win))
    end
    assert.equals(draft, api.nvim_win_get_buf(api.nvim_tabpage_get_win(original)))
    assert.is_true(vim.bo[draft].modified)
    assert.same({ "pending" }, api.nvim_buf_get_lines(draft, 0, -1, false))
    assert.is_nil(vim.uv.fs_stat(root .. "/draft.txt"))
    check_recovery()
  end)

  it("recovers once after the script publishes even if one panel fails to reopen", function()
    local old = config.save_extra_data
    config.save_extra_data = function()
      error("extra data failed")
    end
    local command = require("neo-tree.command")
    local execute = command.execute
    local attempts, nested = 0, nil
    command.execute = function(opts)
      if opts.source == "buffers" and opts.action ~= "close" then
        attempts = attempts + 1
        nested = session.save_session("Nested")
        error("buffers panel failed")
      end
      return execute(opts)
    end
    local ok, result = pcall(session.save_session, "Tree")
    command.execute, config.save_extra_data = execute, old
    assert.is_true(ok, tostring(result))
    assert.is_false(result)
    assert.is_false(nested)
    assert.equals(1, attempts)
    assert.equals(1, vim.fn.filereadable(config.root_dir .. "Tree.vim"))
    assert.equals(0, vim.fn.filereadable(config.root_dir .. "Nested.vim"))
    assert.is_true(vim.wait(3000, function()
      return tree(second) == "filesystem"
    end))
    assert.is_true(session.save_session("Retry"))
  end)

  it("keeps the temporary editor if a save hook renames its file", function()
    vim.cmd.only()
    local editor, buf
    local renamed = root .. "/renamed.txt"
    config.pre_save_cmds = vim.list_extend(vim.list_slice(config.pre_save_cmds), {
      function()
        editor, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
        api.nvim_buf_set_name(buf, renamed)
        return false
      end,
    })
    vim.env.AUTOSESSION_UNIT_TESTING = "1"
    assert.is_false(session.auto_save_session())
    assert.is_true(vim.wait(3000, function()
      return tree(second) == "filesystem" and not vim.t[second].session_sidebar
    end))
    assert.equals(vim.fs.normalize(renamed), vim.fs.normalize(api.nvim_buf_get_name(buf)))
    assert.is_true(api.nvim_win_is_valid(editor))
    assert.equals(buf, api.nvim_win_get_buf(editor))
  end)

  local function veto_with_current_tree(change_layout)
    vim.cmd("Neotree close")
    local owner = api.nvim_get_current_win()
    vim.cmd.vnew()
    local other = api.nvim_get_current_win()
    local draft = api.nvim_get_current_buf()
    api.nvim_buf_set_name(draft, root .. "/notes.txt")
    api.nvim_buf_set_lines(draft, 0, -1, false, { "unpublished" })
    api.nvim_set_current_win(owner)
    require("neo-tree.command").execute({ source = "buffers", position = "current", reveal = false })
    assert.is_true(vim.wait(1000, function()
      return vim.bo.filetype == "neo-tree" and vim.b.neo_tree_position == "current"
    end))
    local reached = false
    config.pre_save_cmds = vim.list_extend(vim.list_slice(config.pre_save_cmds), {
      function()
        change_layout(owner, other, draft)
        reached = true
        return false
      end,
    })
    vim.env.AUTOSESSION_UNIT_TESTING = "1"
    assert.is_false(session.auto_save_session())
    assert.is_true(reached)
    assert.same({ "unpublished" }, api.nvim_buf_get_lines(draft, 0, -1, false))
    assert.is_true(vim.bo[draft].modified)
    assert.equals(other, api.nvim_get_current_win())
    assert.equals(draft, api.nvim_win_get_buf(other))
    return owner, draft
  end

  it("recovers a current-position tree in its own split after a save hook moves focus", function()
    local owner = veto_with_current_tree(function(_, other)
      api.nvim_set_current_win(other)
    end)
    assert.equals("neo-tree", vim.bo[api.nvim_win_get_buf(owner)].filetype)
  end)

  it("leaves an edited fallback visible after a veto", function()
    local fallback
    local owner = veto_with_current_tree(function(win, other)
      fallback = api.nvim_win_get_buf(win)
      api.nvim_buf_set_lines(fallback, 0, -1, false, { "new work" })
      api.nvim_set_current_win(other)
    end)
    assert.equals(fallback, api.nvim_win_get_buf(owner))
    assert.same({ "new work" }, api.nvim_buf_get_lines(fallback, 0, -1, false))
    assert.is_true(vim.bo[fallback].modified)
  end)

  it("keeps a fallback visible if a save hook changes only the BOM", function()
    local fallback, bom
    local owner = veto_with_current_tree(function(win, other)
      fallback = api.nvim_win_get_buf(win)
      bom = not vim.bo[fallback].bomb
      vim.bo[fallback].bomb = bom
      api.nvim_set_current_win(other)
    end)
    assert.equals(fallback, api.nvim_win_get_buf(owner))
    assert.equals(bom, vim.bo[fallback].bomb)
  end)

  it("leaves a replacement buffer in the former explorer window alone", function()
    local owner, draft = veto_with_current_tree(function(win, other, buf)
      api.nvim_win_set_buf(win, buf)
      api.nvim_set_current_win(other)
    end)
    assert.equals(draft, api.nvim_win_get_buf(owner))
    assert.is_nil(tree(second))
  end)

  it("recovers independent current-position trees sharing a source", function()
    vim.cmd("Neotree close")
    local wins = { api.nvim_get_current_win() }
    vim.cmd.vsplit()
    wins[2] = api.nvim_get_current_win()
    for _, win in ipairs(wins) do
      api.nvim_set_current_win(win)
      require("neo-tree.command").execute({
        source = "buffers",
        position = "current",
        reveal = false,
      })
      assert.equals("neo-tree", vim.bo.filetype)
    end
    vim.env.AUTOSESSION_UNIT_TESTING = "1"
    config.pre_save_cmds = vim.list_extend(vim.list_slice(config.pre_save_cmds), {
      function()
        return false
      end,
    })
    assert.is_false(session.auto_save_session())
    for _, win in ipairs(wins) do
      assert.equals("neo-tree", vim.bo[api.nvim_win_get_buf(win)].filetype)
    end
  end)

  it("does not serialize an inert explorer in the inactive tab", function()
    assert.is_true(session.save_session("Tree"))
    local contents = table.concat(vim.fn.readfile(vim.v.this_session), "\n")
    assert.is_nil(contents:find("filetype=neo-tree", 1, true))
    assert.is_true(vim.wait(3000, function()
      return tree(first) == "buffers"
    end))
  end)
end)
