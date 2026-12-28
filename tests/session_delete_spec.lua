describe("auto-session deletion", function()
  local session = require("auto-session")
  local config = require("auto-session.config")
  local root, path, extra, previous, delete, prompt, pre, post, manual
  local function contents()
    local files = {}
    for _, suffix in ipairs(vim.fn.readdir(root)) do
      files[suffix] = vim.fn.readfile(root .. suffix, "b")
    end
    return files
  end

  local function write_companions()
    vim.fn.writefile({ "let g:Example = 1" }, extra)
    vim.fn.writefile({ "sha\nda", "no trailing newline" }, path .. ".shada", "b")
    vim.fn.writefile({ '{"version":1,"views":[]}' }, path .. ".diffview.json")
  end

  before_each(function()
    previous = { config.root_dir, config.auto_save, vim.v.this_session }
    root = vim.fn.tempname() .. " sessions/"
    assert.equals(1, vim.fn.mkdir(root, "p"))
    path, extra = root .. "Example.vim", root .. "Examplex.vim"
    config.root_dir, config.auto_save, vim.v.this_session = root, true, path
    vim.fn.writefile({ "let SessionLoad = 1", "unlet SessionLoad" }, path)
    write_companions()
    pre, post = config.pre_delete_cmds, config.post_delete_cmds
    delete, manual = vim.fn.delete, session.manually_named_session
  end)

  after_each(function()
    if prompt and vim.api.nvim_buf_is_valid(prompt) then
      require("telescope.actions").close(prompt)
    end
    prompt = nil
    config.pre_delete_cmds, config.post_delete_cmds = pre, post
    vim.fn.delete, session.manually_named_session = delete, manual
    config.root_dir, config.auto_save, vim.v.this_session = unpack(previous)
    vim.fn.delete(root, "rf")
  end)

  for _, verb in ipairs({ "delete", "restore" }) do
    for _, missing in ipairs({ "one%20two", "one/20two" }) do
      it("keeps the active review and draft after " .. verb .. " " .. missing, function()
        config.auto_save = false
        assert.is_true(session.save_session("one two"))
        local active = vim.v.this_session
        assert.equals(vim.fs.normalize(root .. "one%20two.vim"), vim.fs.normalize(active))
        local review = active .. ".diffview.json"
        assert.equals(
          0,
          vim.fn.writefile({ '{"version":1,"views":[],"marker":"original"}' }, review)
        )
        local script_id, review_id = vim.uv.fs_stat(active).ino, vim.uv.fs_stat(review).ino
        local draft = vim.api.nvim_create_buf(true, false)
        vim.api.nvim_buf_set_lines(draft, 0, -1, false, { "unsaved draft" })
        local before, scopes = contents(), vim.g.ScopeState
        local ok, err = pcall(function()
          vim.cmd("AutoSession " .. verb .. " " .. missing)
          assert.same(before, contents())
          assert.same(scopes, vim.g.ScopeState)
          assert.equals(script_id, vim.uv.fs_stat(active).ino)
          assert.equals(review_id, vim.uv.fs_stat(review).ino)
          assert.equals(active, vim.v.this_session)
          assert.is_true(session.manually_named_session)
          assert.is_false(config.auto_save)
          assert.is_true(vim.bo[draft].modified)
          assert.same({ "unsaved draft" }, vim.api.nvim_buf_get_lines(draft, 0, -1, false))
        end)
        if vim.api.nvim_buf_is_valid(draft) then
          vim.api.nvim_buf_delete(draft, { force = true })
        end
        if not ok then error(err) end
      end)
    end
  end

  it("does not treat another layout's extra commands as a deletable session", function()
    local before = contents()
    assert.is_false(session.delete_session("Examplex"))
    assert.same(before, contents())
  end)

  it("keeps orphaned extra commands out of explicit deletion", function()
    assert.equals(0, vim.fn.delete(path))
    local before = contents()
    assert.is_false(session.delete_session("Examplex"))
    assert.same(before, contents())
  end)

  it("does not overwrite orphaned extra commands with a new named layout", function()
    assert.equals(0, vim.fn.delete(path))
    local before = contents()
    assert.is_false(session.save_session("Examplex"))
    assert.same(before, contents())
  end)

  it("does not let a picker copy adopt a review left at the destination", function()
    local dest = root .. "weekly%20notes.vim"
    local review = dest .. ".diffview.json"
    local bytes = vim.fn.readfile(path .. ".diffview.json", "b")
    vim.fn.writefile(bytes, review, "b")
    assert.is_false(session.copy_session_file(path, "weekly notes"))
    assert.is_nil(vim.uv.fs_lstat(dest))
    assert.same(bytes, vim.fn.readfile(review, "b"))
    assert.equals(0, vim.fn.delete(review))
    assert.is_true(session.copy_session_file(path, "weekly notes"))
    assert.same(vim.fn.readfile(path, "b"), vim.fn.readfile(dest, "b"))
    assert.is_false(session.copy_session_file(path, "weekly notes"))
  end)

  it("disables autosave for the deleted session and keeps its neighbour", function()
    vim.fn.writefile({ "other" }, root .. "Other.vim")
    assert.is_true(session.delete_session("Example"))
    assert.equals(0, vim.fn.filereadable(path))
    assert.equals(0, vim.fn.filereadable(extra))
    assert.equals(0, vim.fn.filereadable(path .. ".shada"))
    assert.equals(0, vim.fn.filereadable(path .. ".diffview.json"))
    assert.same({ "other" }, vim.fn.readfile(root .. "Other.vim"))
    assert.equals("", vim.v.this_session)
    assert.is_false(config.auto_save)
  end)

  it("deletes the directory layout from the shortcut while a named review is active", function()
    session.manually_named_session = false
    assert.is_true(session.save_session())
    local directory = vim.v.this_session
    assert.is_true(session.save_session("weekly notes"))
    local named = vim.v.this_session
    local review = named .. ".diffview.json"
    assert.equals(0, vim.fn.writefile({ "named review" }, review))
    local script = vim.fn.readfile(named, "b")
    vim.api.nvim_feedkeys(vim.keycode("<leader>wD"), "mx", false)
    assert.is_nil(vim.uv.fs_stat(directory))
    assert.equals(named, vim.v.this_session)
    assert.is_true(session.manually_named_session)
    assert.is_true(config.auto_save)
    assert.same(script, vim.fn.readfile(named, "b"))
    assert.same({ "named review" }, vim.fn.readfile(review))
  end)

  it("clears the active manual name even with autosave disabled", function()
    config.auto_save = false
    vim.cmd("AutoSession save weekly notes")
    local named = root .. "weekly%20notes.vim"
    assert.equals(named, vim.v.this_session)
    assert.is_true(session.manually_named_session)
    local during_post
    config.post_delete_cmds = {
      function()
        during_post = session.manually_named_session
      end,
    }
    vim.cmd("AutoSession delete weekly notes")
    assert.is_nil(vim.uv.fs_lstat(named))
    assert.equals("", vim.v.this_session)
    assert.is_false(session.manually_named_session)
    assert.is_false(during_post)
    assert.is_false(config.auto_save)
  end)

  it("resolves relative picker paths before a pre-delete hook changes directories", function()
    local cwd = vim.fn.getcwd(-1, -1)
    local other = vim.fn.tempname()
    vim.fn.mkdir(other, "p")
    assert(vim.uv.fs_copyfile(path, other .. "/Example.vim"))
    config.pre_delete_cmds = {
      function()
        vim.cmd.cd(other)
      end,
    }
    vim.cmd.cd(root)
    local ok, result = pcall(session.delete_session_file, "Example.vim", "Example")
    vim.cmd.cd(cwd)
    assert.is_true(ok, result)
    assert.is_true(result)
    assert.equals("", vim.v.this_session)
    assert.is_nil(vim.uv.fs_stat(path))
    assert.equals(1, vim.fn.filereadable(other .. "/Example.vim"))
  end)

  if vim.fn.has("linux") == 1 then
    local function rewrite(file, text, flags)
      local before = vim.uv.fs_stat(file)
      assert.equals(0, vim.fn.writefile({ text }, file, flags or ""))
      -- Same-inode rewrites can share a filesystem clock tick. Restore
      -- mtime and observe the ctime change that distinguishes this version.
      assert.is_true(
        vim.wait(10, function()
          assert(vim.uv.fs_utime(file, 100000, 100000))
          return not vim.deep_equal(before.ctime, vim.uv.fs_stat(file).ctime)
        end, 1),
        "filesystem ctime did not advance"
      )
    end

    it("leaves a rewritten review alone when a hook restores its mtime", function()
      local review = path .. ".diffview.json"
      assert(vim.uv.fs_utime(review, 100000, 100000))
      config.pre_delete_cmds = {
        function()
          rewrite(review, '{"version":2,"views":[]}')
        end,
      }
      assert.is_true(session.delete_session("Example"))
      assert.same({ '{"version":2,"views":[]}' }, vim.fn.readfile(review))
    end)

    it("rejects a same-size rewrite even when pre-delete restores mtime", function()
      assert(vim.uv.fs_utime(path, 100000, 100000))
      local old = vim.uv.fs_stat(path)
      config.pre_delete_cmds = {
        function()
          rewrite(path, string.rep("a", old.size), "b")
        end,
      }
      assert.is_false(session.delete_session("Example"))
      local now = vim.uv.fs_stat(path)
      assert.equals(old.ino, now.ino)
      assert.equals(old.size, now.size)
      assert.same(old.mtime, now.mtime)
      assert.are_not.same(old.ctime, now.ctime)
      assert.equals(path, vim.v.this_session)
      assert.is_true(config.auto_save)
    end)
  end

  it("does not detach a different active session with the same filename", function()
    local other = vim.fn.tempname()
    vim.fn.mkdir(other, "p")
    other = other .. "/Example.vim"
    assert.equals(0, vim.fn.writefile({ "another session" }, other))
    vim.v.this_session = other
    session.manually_named_session = true
    assert.is_true(session.delete_session_file(path, "Example"))
    assert.equals(other, vim.v.this_session)
    assert.is_true(session.manually_named_session)
    assert.same({ "another session" }, vim.fn.readfile(other))
    assert.is_true(config.auto_save)
  end)

  local function fail_once()
    local attempts = 0
    vim.fn.delete = function(file, ...)
      if file == path then
        attempts = attempts + 1
        if attempts == 1 then return -1 end
      end
      return delete(file, ...)
    end
    return function()
      return attempts
    end
  end

  it("keeps every byte when the command cannot remove the main script", function()
    local before, attempts, hooks = contents(), fail_once(), {}
    config.pre_delete_cmds = {
      function()
        table.insert(hooks, "pre")
      end,
    }
    config.post_delete_cmds = {
      function()
        table.insert(hooks, "post")
      end,
    }
    local ok, err = pcall(vim.cmd, "AutoSession delete Example")
    if not ok then assert.is_truthy(tostring(err):find("Failed to delete session", 1, true)) end
    assert.same({ "pre" }, hooks)
    assert.equals(1, attempts())
    assert.same(before, contents())
    assert.equals(path, vim.v.this_session)
    assert.is_true(config.auto_save)
    vim.cmd("AutoSession delete Example")
    assert.same({ "pre", "pre", "post" }, hooks)
    assert.equals(2, attempts())
    assert.same({}, contents())
  end)

  it("passes an exact boolean to the picker for a failed deletion and retry", function()
    local state = require("telescope.actions.state")
    local original, decision = state.get_current_picker, nil
    local entry = {
      path = path,
      display = function()
        return "Example"
      end,
    }
    local attempts = fail_once()
    local function choose_entry(_, choose)
      decision = choose(entry)
    end
    state.get_current_picker = function()
      return { delete_selection = choose_entry }
    end
    local ok, err = pcall(function()
      local action = require("auto-session.pickers.telescope_actions").delete_session
      action(0)
      assert.is_false(decision)
      action(0)
      assert.is_true(decision)
      assert.equals(2, attempts())
    end)
    state.get_current_picker = original
    if not ok then error(err) end
  end)

  for _, suffix in ipairs({ "x.vim", ".vim.diffview.json" }) do
    it("refuses to migrate a legacy layout over an existing " .. suffix, function()
      local lib = require("auto-session.lib")
      local name = "legacy/project"
      local old = root .. lib.legacy_escape_session_name(name) .. ".vim"
      vim.fn.writefile(vim.fn.readfile(path), old)
      vim.fn.writefile({ "let g:OrphanRan = 1" }, root .. lib.escape_session_name(name) .. suffix)
      local before = contents()
      assert.is_false(session.restore_session(name))
      assert.is_nil(vim.g.OrphanRan)
      assert.same(before, contents())
    end)
  end

  it("deletes a legacy name by its resolved path and keeps an adjacent layout", function()
    local name = "legacy/project"
    local filename = require("auto-session.lib").legacy_escape_session_name(name)
    local legacy = root .. filename .. ".vim"
    local adjacent = root .. filename .. "x.vim"
    local layout = vim.fn.readfile(path)
    vim.fn.writefile(layout, legacy)
    vim.fn.writefile(layout, adjacent)
    vim.v.this_session = legacy
    if vim.fn.has("win32") == 1 then
      -- legacy-project.vim is a valid current name on Windows.
      local before = contents()
      assert.is_false(session.delete_session(name))
      assert.same(before, contents())
      assert.equals(legacy, vim.v.this_session)
      assert.is_true(config.auto_save)
      return
    end
    assert.is_true(session.delete_session(name))
    assert.is_nil(vim.uv.fs_stat(legacy))
    assert.same(layout, vim.fn.readfile(adjacent))
    assert.equals("", vim.v.this_session)
    assert.is_false(config.auto_save)
  end)

  it("does not unlink a review replaced inside a delayed pre-delete callback", function()
    local review = path .. ".diffview.json"
    config.pre_delete_cmds = {
      function()
        local stage = review .. ".tmp"
        assert.equals(0, vim.fn.writefile({ "new owner" }, stage))
        assert(vim.uv.fs_rename(stage, review))
      end,
    }
    assert.is_true(session.delete_session("Example"))
    assert.same({ "new owner" }, vim.fn.readfile(review))
  end)

  it("ignores review staging files without deleting them or hiding ordinary sessions", function()
    local temps = { path .. ".diffview.json.tmp", path .. ".diffview.json.A1f4TB" }
    for _, file in ipairs(temps) do
      assert.equals(0, vim.fn.writefile({ "staged" }, file))
    end
    vim.cmd("AutoSession search")
    prompt = vim.api.nvim_get_current_buf()
    local picker = require("telescope.actions.state").get_current_picker(prompt)
    assert.is_true(vim.wait(3000, function()
      return picker:get_selection() ~= nil
    end))
    assert.equals(1, picker.manager:num_results())
    assert.equals(path, picker:get_selection().path)
    assert.is_true(session.delete_session("Example"))
    for _, file in ipairs(temps) do
      assert.same({ "staged" }, vim.fn.readfile(file))
    end
  end)

  it("keeps metadata out of a resumed picker and restores the alternate name", function()
    local previous_control = config.session_lens.session_control
    local ok, err = pcall(function()
      config.auto_save = false
      config.session_lens.session_control =
        { control_dir = root, control_filename = "control.json" }
      assert.is_true(session.save_session("weekly notes"))
      local alternate = vim.v.this_session
      vim.v.this_session = path
      vim.fn.writefile(
        { vim.json.encode({ current = path, alternate = alternate }) },
        root .. "control.json"
      )
      for _, suffix in ipairs({ ".tmp", ".aBC456" }) do
        vim.fn.writefile({ "metadata" }, path .. ".diffview.json" .. suffix)
      end
      local function check_picker()
        prompt = vim.api.nvim_get_current_buf()
        local picker = require("telescope.actions.state").get_current_picker(prompt)
        assert.is_true(vim.wait(3000, function()
          return picker:get_selection() ~= nil
        end))
        local rows = {}
        for row in picker.manager:iter() do
          rows[row.path] = true
        end
        assert.same({ [path] = true, [alternate] = true }, rows)
      end
      vim.cmd("AutoSession search")
      check_picker()
      require("telescope.actions").close(prompt)
      require("telescope.builtin").resume()
      check_picker()
      vim.cmd.startinsert()
      vim.api.nvim_feedkeys(vim.keycode("<C-u><C-s>"), "mx", false)
      assert.is_true(vim.wait(3000, function()
        return vim.v.this_session == alternate
      end))
      assert.is_true(session.manually_named_session)
    end)
    config.session_lens.session_control = previous_control
    if not ok then error(err) end
  end)

  local function check_retry(resume)
    assert.is_true(session.save_session("Example"))
    -- A normal layout intentionally retires old companions.
    write_companions()
    local before, attempts, pres, posts = contents(), fail_once(), 0, 0
    config.pre_delete_cmds = {
      function()
        pres = pres + 1
      end,
    }
    assert.equals(4, vim.tbl_count(before))
    config.post_delete_cmds = {
      function()
        posts = posts + 1
      end,
    }
    vim.cmd("AutoSession search")
    assert.equals("TelescopePrompt", vim.bo.filetype)
    local function active_picker()
      prompt = vim.api.nvim_get_current_buf()
      return require("telescope.actions.state").get_current_picker(prompt)
    end
    local picker = active_picker()
    local function selected()
      local row = picker:get_selection()
      return row and row.path == path
    end
    assert.is_true(vim.wait(3000, function()
      return picker:get_selection() ~= nil
    end))
    if resume then
      require("telescope.actions").close(prompt)
      require("telescope.builtin").resume()
      picker = active_picker()
      assert.is_true(vim.wait(3000, selected))
    end
    -- The .vim.diffview.json file must never become a second session.
    assert.equals(1, picker.manager:num_results())
    assert.is_true(selected())
    assert.is_function(vim.fn.maparg("<C-d>", "i", false, true).callback)
    -- Observe the decision at Telescope's boundary. Nil also removes a row.
    local decision, delete_selection = nil, picker.delete_selection
    function picker:delete_selection(choose)
      return delete_selection(self, function(entry)
        decision = choose(entry)
        return decision
      end)
    end
    local refreshed
    picker:register_completion_callback(function()
      refreshed = true
    end)
    local function ctrl_d()
      refreshed = false
      -- Exercise the installed insert-mode mapping, including after :Telescope resume.
      vim.cmd.startinsert()
      vim.api.nvim_feedkeys(vim.keycode("<C-u><C-d>"), "mx", false)
      assert.is_true(vim.wait(3000, function()
        return refreshed
      end))
    end
    ctrl_d()
    assert.equals(1, attempts())
    assert.is_false(decision)
    assert.equals(1, pres)
    assert.equals(0, posts)
    assert.same(before, contents())
    assert.equals(path, vim.v.this_session)
    assert.is_true(config.auto_save)
    assert.equals(prompt, vim.api.nvim_get_current_buf())
    assert.equals(1, picker.manager:num_results())
    assert.is_true(selected())

    ctrl_d()
    assert.equals(2, attempts())
    assert.is_true(decision)
    assert.equals(0, picker.manager:num_results())
    assert.same({}, contents())
    assert.equals("", vim.v.this_session)
    assert.is_false(config.auto_save)
    assert.equals(2, pres)
    assert.equals(1, posts)
  end

  it("keeps a failed deletion selected and accepts a retry in the same picker", function()
    check_retry(false)
  end)

  it("keeps the retry action when Telescope resumes cached results", function()
    check_retry(true)
  end)
end)
