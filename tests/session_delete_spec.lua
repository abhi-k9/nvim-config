describe("auto-session deletion", function()
  local session = require("auto-session")
  local config = require("auto-session.config")
  local root, path, extra, previous, delete, prompt, post, manual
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
    delete, post, manual = vim.fn.delete, config.post_delete_cmds, session.manually_named_session
  end)

  after_each(function()
    if prompt and vim.api.nvim_buf_is_valid(prompt) then
      require("telescope.actions").close(prompt)
    end
    prompt = nil
    vim.fn.delete, config.post_delete_cmds, session.manually_named_session = delete, post, manual
    config.root_dir, config.auto_save, vim.v.this_session = unpack(previous)
    vim.fn.delete(root, "rf")
  end)

  it("does not treat another layout's extra commands as a deletable session", function()
    local before = contents()
    assert.is_false(session.delete_session("Examplex"))
    assert.same(before, contents())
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

  it("does not detach a different active session with the same filename", function()
    local other = vim.fn.tempname() .. "/Example.vim"
    vim.v.this_session = other
    assert.is_true(session.delete_session_file(path, "Example"))
    assert.equals(other, vim.v.this_session)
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
    local before, attempts = contents(), fail_once()
    vim.cmd("silent! AutoSession delete Example")
    assert.equals(1, attempts())
    assert.same(before, contents())
    assert.equals(path, vim.v.this_session)
    assert.is_true(config.auto_save)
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

  local function check_retry(resume)
    assert.is_true(session.save_session("Example"))
    -- A normal layout intentionally retires old companions.
    write_companions()
    local before, attempts, posts = contents(), fail_once(), 0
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
    local remove = vim.fn.maparg("<C-d>", "i", false, true).callback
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
      remove()
      assert.is_true(vim.wait(3000, function()
        return refreshed
      end))
    end
    ctrl_d()
    assert.equals(1, attempts())
    assert.is_false(decision)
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
    assert.equals(1, posts)
  end

  it("keeps a failed deletion selected and accepts a retry in the same picker", function()
    check_retry(false)
  end)

  it("keeps the retry action when Telescope resumes cached results", function()
    check_retry(true)
  end)
end)
