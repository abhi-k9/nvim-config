describe("session scope ordering", function()
  local spec, scope, first_buf, second_buf, first_tab, second_tab

  before_each(function()
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
    scope = require("scope")
    spec = dofile(vim.fn.getcwd() .. "/lua/plugins/session.lua")
    vim.cmd("enew")
    first_buf, first_tab = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_tabpage()
    vim.api.nvim_buf_set_name(first_buf, vim.fn.tempname() .. "-first.txt")
    vim.cmd("tabnew")
    second_buf, second_tab = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_tabpage()
    vim.api.nvim_buf_set_name(second_buf, vim.fn.tempname() .. "-second.txt")
    vim.cmd("tabmove 0")
  end)

  after_each(function()
    vim.g.ScopeState = nil
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! %bwipeout!")
  end)

  local function save_scopes()
    local hook = spec.opts.pre_save_cmds[3]
    if type(hook) == "string" then
      vim.cmd(hook)
    else
      hook()
    end
  end

  it("serializes in visual tab order after moving a tab", function()
    save_scopes()
    local saved = vim.json.decode(vim.g.ScopeState)
    assert.are.equal(vim.api.nvim_buf_get_name(second_buf), saved.cache[1][1])
    assert.are.equal(vim.api.nvim_buf_get_name(first_buf), saved.cache[2][1])
  end)

  it("omits runtime buffers from the saved tab map without unlisting them", function()
    local buf = vim.api.nvim_create_buf(true, true)
    vim.api.nvim_buf_set_name(buf, "session-runtime-panel")
    save_scopes()
    assert.is_nil(vim.g.ScopeState:find("session-runtime-panel", 1, true))
    assert.is_true(vim.bo[buf].buflisted)
  end)

  it("does not import an earlier session's map when the incoming session has none", function()
    local old = vim.fn.tempname() .. "-previous.txt"
    vim.g.ScopeState = vim.json.encode({ cache = { { old } } })
    spec.opts.pre_restore_cmds[1]("incoming")
    spec.opts.post_restore_cmds[1]()
    assert.equals(-1, vim.fn.bufnr(old))
  end)

  it("restores moved tabs without assigning their buffers to another tab", function()
    save_scopes()
    spec.opts.post_restore_cmds[1]()
    assert.are.same({ second_buf }, scope.buffers(second_tab))
    assert.are.same({ first_buf }, scope.buffers(first_tab))
  end)

  it("recovers a file missing from the saved map in the tab displaying it", function()
    vim.g.ScopeState =
      vim.json.encode({ cache = { { vim.api.nvim_buf_get_name(second_buf) }, {} } })
    spec.opts.post_restore_cmds[1]()
    assert.same({ first_buf }, scope.buffers(first_tab))
    assert.same({ second_buf }, scope.buffers(second_tab))
    assert.is_false(vim.bo[first_buf].buflisted)
    vim.api.nvim_set_current_tabpage(first_tab)
    assert.is_true(vim.bo[first_buf].buflisted)
    assert.is_false(vim.bo[second_buf].buflisted)
  end)

  it("repairs missing tab membership even when another tab owns the same file", function()
    local name = vim.api.nvim_buf_get_name(second_buf)
    vim.api.nvim_buf_set_lines(second_buf, 0, -1, false, { "unsaved" })
    vim.cmd.split()
    -- A partial map only records this file on the inactive tab.
    vim.g.ScopeState = vim.json.encode({ cache = { {}, { name } } })
    spec.opts.post_restore_cmds[1]()
    assert.is_true(vim.bo[second_buf].buflisted)
    assert.same({ second_buf }, scope.buffers(second_tab))
    assert.same({ second_buf, first_buf }, scope.buffers(first_tab))
    vim.api.nvim_set_current_tabpage(first_tab)
    assert.is_true(vim.bo[second_buf].buflisted)
    vim.api.nvim_set_current_tabpage(second_tab)
    assert.is_true(vim.bo[second_buf].buflisted)
    assert.same({ "unsaved" }, vim.api.nvim_buf_get_lines(second_buf, 0, -1, false))
    assert.is_true(vim.bo[second_buf].modified)
  end)

  it("keeps the active tab's listing when only the inactive membership is missing", function()
    vim.api.nvim_win_set_buf(vim.api.nvim_tabpage_get_win(first_tab), second_buf)
    local name = vim.api.nvim_buf_get_name(second_buf)
    vim.g.ScopeState = vim.json.encode({ cache = { { name }, {} } })
    spec.opts.post_restore_cmds[1]()
    assert.is_true(vim.bo[second_buf].buflisted)
    assert.same({ second_buf }, scope.buffers(first_tab))
    assert.is_true(vim.tbl_contains(scope.buffers(second_tab), second_buf))
  end)

  local function observe_restore(on_pins, reconcile)
    local auto = require("auto-session")
    local config = require("auto-session.config")
    local previous, old_line = config.post_restore_cmds, package.loaded.bufferline
    local api = "persistent-breakpoints.api"
    local old_breakpoints, old_reconcile = package.loaded[api], scope.reconcile
    local calls = {}
    package.loaded.bufferline = {
      restore_pins = function()
        table.insert(calls, "pins")
        if on_pins then on_pins() end
      end,
      restore_order = function()
        table.insert(calls, "order")
      end,
    }
    package.loaded[api] = {
      load_breakpoints = function()
        table.insert(calls, "breakpoints")
      end,
    }
    scope.reconcile = reconcile or old_reconcile
    config.post_restore_cmds = spec.opts.post_restore_cmds
    local ok, err = pcall(auto.run_cmds, "post_restore", "incoming")
    config.post_restore_cmds, package.loaded.bufferline = previous, old_line
    package.loaded[api], scope.reconcile = old_breakpoints, old_reconcile
    assert.is_true(ok, tostring(err))
    return calls
  end

  it("skips dependent work when Scope throws but still reloads breakpoints", function()
    local calls = observe_restore(nil, function()
      error("reconciliation failed")
    end)
    assert.same({ "breakpoints" }, calls)
  end)

  it("stops applying buffer order when pin restoration replaces the session", function()
    local calls = observe_restore(function()
      vim.g.ScopeState = '{"cache":[[]]}'
    end)
    assert.same({ "pins", "breakpoints" }, calls)
  end)

  it("restores pins and order after scope recreates a hidden buffer", function()
    local line = require("bufferline")
    line.setup({})
    local name = vim.fn.tempname() .. ",hidden.lua"
    vim.g.ScopeState = vim.json.encode({ cache = { {}, { name } } })
    vim.g.BufferlinePinnedBuffers = "bufferline-pins-v1:" .. vim.json.encode({ name })
    vim.g.BufferlinePositions = vim.json.encode({ name, vim.api.nvim_buf_get_name(second_buf) })
    vim.api.nvim_exec_autocmds("SessionLoadPost", {})
    for _, hook in ipairs(spec.opts.post_restore_cmds) do
      hook()
    end
    local hidden = scope.buffers(first_tab)[1]
    assert.is_true(line.is_pinned(hidden))
    assert.same({ hidden, second_buf }, require("bufferline.state").custom_sort)
    assert.is_false(vim.bo[hidden].buflisted)
    vim.g.BufferlinePinnedBuffers = nil
    vim.g.BufferlinePositions = nil
  end)

  it("restores hidden filenames literally without executing Ex syntax", function()
    local name = vim.fn.tempname() .. " hidden | let g:session_filename_executed = 1"
    vim.g.ScopeState = vim.json.encode({ cache = { { name }, {} }, last_tab = 0 })
    vim.g.session_filename_executed = nil
    -- Inspect the serialized order before reconciliation adds the visible file.
    local ok, err = pcall(require("config.session").restore_scopes)
    local executed = vim.g.session_filename_executed
    vim.g.session_filename_executed = nil
    assert.is_nil(executed)
    assert.is_true(ok, tostring(err))
    assert.equals(name, vim.api.nvim_buf_get_name(scope.buffers(second_tab)[1]))
  end)

  it("preserves all current buffer visibility when saved scope metadata is malformed", function()
    local hidden = vim.api.nvim_create_buf(false, false)
    vim.api.nvim_buf_set_name(hidden, vim.fn.tempname() .. "-hidden.txt")
    local before = {}
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
      before[b] = vim.bo[b].buflisted
    end
    vim.g.ScopeState = "{invalid JSON"
    local ok, err = pcall(spec.opts.post_restore_cmds[1])
    assert.is_true(ok, tostring(err))
    for b, listed in pairs(before) do
      assert.equals(listed, vim.bo[b].buflisted)
    end
  end)

  it("does not toggle buffer visibility merely to capture the current tab", function()
    local events = 0
    local id = vim.api.nvim_create_autocmd({ "BufAdd", "BufDelete" }, {
      callback = function()
        events = events + 1
      end,
    })
    local ok, err = pcall(save_scopes)
    vim.api.nvim_del_autocmd(id)
    assert.is_true(ok, tostring(err))
    assert.equals(0, events)
  end)

  it("does not publish a stale tab map if creating a buffer changes the layout", function()
    vim.g.ScopeState = vim.json.encode({ cache = { { vim.fn.tempname() .. "-new.txt" }, {} } })
    local opened, snapshot
    local id = vim.api.nvim_create_autocmd("BufNew", {
      once = true,
      callback = function()
        vim.cmd("tabnew")
        opened = vim.api.nvim_get_current_tabpage()
        snapshot = scope.snapshot()
      end,
    })
    local ok, err = pcall(spec.opts.post_restore_cmds[1])
    pcall(vim.api.nvim_del_autocmd, id)
    local after = scope.snapshot()
    if opened and vim.api.nvim_tabpage_is_valid(opened) then vim.cmd("tabclose!") end
    assert.is_true(ok, tostring(err))
    assert.is_not_nil(opened)
    assert.same(snapshot, after)
  end)

  it("saves and restores without scope.nvim while clearing stale scope metadata", function()
    vim.api.nvim_del_user_command("ScopeSaveState")
    vim.api.nvim_del_user_command("ScopeLoadState")
    local saved = package.loaded.scope
    package.loaded.scope = nil
    vim.g.ScopeState = '{"cache":[["stale.txt"]]}'
    local ok, err = pcall(function()
      save_scopes()
      assert.is_nil(vim.g.ScopeState)
      spec.opts.post_restore_cmds[1]()
      assert.is_nil(package.loaded.scope)
    end)
    package.loaded.scope = saved
    require("scope").setup({})
    assert.is_true(ok, tostring(err))
  end)

  it("keeps old terminal URIs and one-shot Git messages out of recovered files", function()
    local git = vim.api.nvim_create_buf(false, false)
    vim.api.nvim_buf_set_name(git, vim.fn.tempname() .. "-COMMIT_EDITMSG")
    vim.bo[git].filetype = "gitcommit"
    vim.g.ScopeState = vim.json.encode({ cache = { { "term://expired" } } })
    spec.opts.post_restore_cmds[1]()
    assert.equals(-1, vim.fn.bufnr("term://expired"))
    assert.is_false(vim.bo[git].buflisted)
    assert.same({ first_buf }, scope.buffers(first_tab))
    assert.same({ second_buf }, scope.buffers(second_tab))
  end)

  it("stops recovery when a callback replaces the session metadata", function()
    local first, stale = vim.fn.tempname(), vim.fn.tempname()
    vim.g.ScopeState = vim.json.encode({ cache = { { first, stale } } })
    vim.api.nvim_create_autocmd("BufNew", {
      once = true,
      callback = function()
        vim.g.ScopeState = nil
      end,
    })
    assert.is_false(require("config.session").restore_scopes())
    assert.equals(-1, vim.fn.bufnr(stale))
    assert.is_true(vim.bo[second_buf].buflisted)
  end)

  it("round-trips native literal filenames with the configured Scope checkout", function()
    local result = vim
      .system({
        vim.v.progpath,
        "--headless",
        "--noplugin",
        "-u",
        "NONE",
        "-l",
        "tests/fixtures/session_scope.lua",
        require("lazy.core.config").plugins["scope.nvim"].dir,
      }, { text = true })
      :wait(5000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, result.stderr)
    assert.is_truthy((result.stdout .. result.stderr):find("session scope fixture passed", 1, true))
  end)
end)
