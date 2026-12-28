-- Attach a real UI so ScrollView initializes through the shipped Lazy event.
-- Look at rendered cells rather than its sign registry or cached hunk tables.
local rpc = dofile("tests/fixtures/embedded.lua")
describe("latest change in the overview", function()
  it("bounds empty inserts and follows edits across a sign toggle", function()
    dofile("tests/fixtures/scrollbar_insert.lua")(".", "tests/child_init.lua")
  end)
end)

describe("right-hand file overview", function()
  local editor, fixture, root, plain, env
  local function eval(code, ...)
    return rpc.eval(editor, code, ...)
  end
  local function keys(input)
    rpc.keys(editor, input)
  end
  local function expect(condition)
    local ok = rpc.wait_for(editor, "return " .. condition, 5000, 20)
    if not ok then
      error(condition .. " | " .. eval([[
        return vim.inspect({error=vim.v.errmsg, add=overview("+"), change=overview("~"),
          delete=overview("-"), latest=overview("*"), status=vim.b.gitsigns_status_dict,
          filetype=vim.bo.filetype, modified=vim.bo.modified})
      ]]))
    end
  end

  local function expect_initial_diff()
    -- Gitsigns publishes repository metadata before it attaches. Only the
    -- first diff supplies counts, and detaching before then has no effect.
    expect("(vim.b.gitsigns_status_dict or {}).changed == 0")
  end

  before_each(function()
    -- Never let Git's hook environment redirect staging to the caller's index.
    env = {}
    for _, key in ipairs({ "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR" }) do
      env[key] = vim.env[key] or false
      vim.env[key] = nil
    end
    fixture = vim.fn.tempname()
    root = fixture .. "/repo"
    plain = fixture .. "/outside/standalone.txt"
    vim.fn.mkdir(vim.fs.dirname(plain), "p")
    -- The temporary directory itself might be inside a checkout.
    env.GIT_CEILING_DIRECTORIES = vim.env.GIT_CEILING_DIRECTORIES or false
    vim.env.GIT_CEILING_DIRECTORIES = fixture
    vim.fn.mkdir(root, "p")
    local lines = {}
    for i = 1, 300 do
      lines[i] = tostring(i)
    end
    vim.fn.writefile(lines, plain)
    vim.fn.writefile(lines, root .. "/sample.txt")
    local function git(...)
      local result = vim.system({ "git", "-C", root, ... }):wait(10000)
      assert.equals(0, result.code, result.stderr)
    end
    git("init", "-q")
    git("config", "core.autocrlf", "false")
    git("add", "sample.txt")
    git(
      "-c",
      "user.name=Test",
      "-c",
      "user.email=test@example.invalid",
      "-c",
      "commit.gpgsign=false",
      "commit",
      "-qm",
      "base"
    )
  end)

  local function start(init, before_attach)
    editor = rpc.start({
      vim.v.progpath,
      "--embed",
      "--headless",
      "--noplugin",
      "-i",
      "NONE",
      "-u",
      init or "tests/child_init.lua",
    }, { env = { NVIM_OFFLINE = "1" } })
    eval([[
      vim.g.tooling_reminder_days = 0
      api = vim.api
      function overview(symbol)
        for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
          local ft = vim.bo[api.nvim_win_get_buf(win)].filetype
          if ft == "scrollview" or ft == "scrollview_sign" then
            local pos = vim.fn.win_screenpos(win)
            if api.nvim_win_get_width(win) ~= 1 then error("unexpected width") end
            local right = vim.fn.win_screenpos(0)[2] + api.nvim_win_get_width(0) - 1
            if not symbol and ft == "scrollview" and pos[2] == right then return pos[1] end
            if symbol and vim.fn.screenstring(pos[1],pos[2]) == symbol then return pos[1] end
          end
        end
      end
    ]])
    if before_attach then before_attach() end
    vim.rpcrequest(editor.id, "nvim_ui_attach", 92, 32, { rgb = true })
    if before_attach then return end
    eval("vim.cmd.edit(...)", root .. "/sample.txt")
    expect("overview() ~= nil")
  end

  after_each(function()
    rpc.stop(editor)
    editor = nil
    for key, value in pairs(env) do
      vim.env[key] = value or nil
    end
    vim.fn.delete(fixture, "rf")
  end)

  it("isolates inline deletions and releases virtual lines on close and detach", function()
    start()
    expect_initial_diff()
    eval([[
      function virtual_lines()
        return #api.nvim_buf_get_extmarks(0, -1, 0, -1, {type = "virt_lines"})
      end
      function after_five(win)
        local pos = vim.fn.screenpos(win, 5, 1)
        return vim.fn.screenstring(pos.row + 1, pos.col)
      end
      original = api.nvim_get_current_win()
      vim.cmd.vsplit()
      split = api.nvim_get_current_win()
      api.nvim_buf_set_lines(0, 5, 6, false, {})
    ]])
    expect([[overview("-") and after_five(split) == "7" and virtual_lines() == 0]])
    keys("5G")
    expect([[vim.fn.line(".") == 5]])
    keys(" gp")
    expect([[after_five(split) == "6" and after_five(original) == "7" and virtual_lines() == 1]])
    keys("j")
    expect([[after_five(split) == "7" and virtual_lines() == 0]])
    -- Persistent previews have a separate lifetime for each window.
    eval([[require("gitsigns").toggle_deleted(true)]])
    expect([[after_five(original) == "6" and after_five(split) == "6" and virtual_lines() == 2]])
    eval("vim.cmd.close()")
    expect([[after_five(original) == "6" and virtual_lines() == 1]])
    -- Reopening the split must give the new window its own preview even
    -- when the renderer reuses the closed window's namespace.
    eval([[vim.cmd.vsplit(); split = api.nvim_get_current_win()]])
    expect([[after_five(original) == "6" and after_five(split) == "6" and virtual_lines() == 2]])
    eval([[vim.cmd("Gitsigns detach")]])
    expect([[after_five(original) == "7" and after_five(split) == "7"
      and not overview("-") and virtual_lines() == 0]])
  end)

  it("clears the unstaged mark on staging and detach, retaining the unsaved edit", function()
    start()
    expect_initial_diff()
    eval([[
      api.nvim_buf_set_lines(0,9,10,false,{"draft"})
      api.nvim_win_set_cursor(0,{10,0})
    ]])
    expect([[overview("~") ~= nil]])
    keys(" gs")
    expect([[vim.b.gitsigns_status_dict.changed == 0 and not overview("~")]])
    keys(" gs")
    expect([[overview("~") ~= nil]])
    eval([[vim.cmd("Gitsigns detach")]])
    expect([[not overview("~") and overview() ~= nil]])
    assert.equals("draft", eval("return vim.fn.getline(10)"))
    assert.equals("10", vim.fn.readfile(root .. "/sample.txt")[10])
  end)

  it("follows a moved hunk without a totals change and clears marks after undo", function()
    start()
    expect_initial_diff()
    -- Drive the idle boundary ourselves after the asynchronous diff is ready.
    eval([[
      vim.o.updatetime = 60000
      function first_change()
        local hunks = require("gitsigns").get_hunks(0)
        return hunks and hunks[1] and hunks[1].added.start
      end
      api.nvim_buf_set_lines(0,29,30,false,{"edited"})
    ]])
    expect([[overview("~") and overview("~") < 10]])
    eval([[
      api.nvim_buf_set_lines(0,29,30,false,{"30"})
      api.nvim_buf_set_lines(0,269,270,false,{"edited"})
    ]])
    expect("first_change() == 270")
    eval([[api.nvim_exec_autocmds("CursorHold",{})]])
    expect([[overview("~") and overview("~") > 20]])
    keys("uu")
    expect([[not vim.bo.modified and not overview("~")]])
    eval([[
      api.nvim_buf_set_lines(0,0,1,false,{})
      api.nvim_buf_set_lines(0,220,220,false,{"inserted"})
    ]])
    expect([[overview("-") and overview("+")]])
    assert.equals("1", vim.fn.readfile(root .. "/sample.txt")[1])
  end)

  it(
    "tracks diagnostics, search, viewport and the global toggle without touching the draft",
    function()
      start()
      local tick = eval([[
      api.nvim_buf_set_lines(0,5,6,false,{"draft"})
      ns = api.nvim_create_namespace("overview_test")
      vim.diagnostic.set(ns,0,{
        {lnum=50,col=0,message="error",severity=1},
        {lnum=255,col=0,message="warning",severity=2},
      })
      return vim.b.changedtick
    ]])
      expect([[overview("E") and overview("W")]])
      keys("/^160$<CR>")
      expect([[overview("=") and overview() and overview() > 5]])
      keys("<Esc>")
      expect([[not overview("=") and overview("E")]])
      keys(" wb")
      expect("not vim.g.scrollview_enabled and not overview()")
      eval([[vim.cmd.vsplit()]])
      assert.is_false(eval("return vim.g.scrollview_enabled"))
      keys(" wb")
      expect([[overview("W") and overview()]])
      eval([[vim.diagnostic.reset(ns,0)]])
      expect([[not overview("W") and not overview("E")]])
      assert.equals(tick, eval("return vim.b.changedtick"))
      assert.equals("draft", eval("return vim.fn.getline(6)"))
    end
  )

  it("compares a standalone file with its last save through undo, redo and reload", function()
    start()
    eval("vim.cmd.edit(...)", plain)
    expect("overview() and vim.b.gitsigns_status_dict == nil")
    eval([[api.nvim_buf_set_lines(0,89,90,false,{"draft"})]])
    expect([[overview("~") and not overview("*")]])
    assert.equals("90", vim.fn.readfile(plain)[90])
    keys("u")
    expect([[not vim.bo.modified and not overview("~")]])
    keys("<C-r>")
    expect([[vim.bo.modified and overview("~")]])
    eval("vim.cmd.write()")
    expect([[not overview("~") and overview("*")]])
    assert.equals("draft", vim.fn.readfile(plain)[90])
    -- Undo across the write boundary compares with the new contents.
    keys("u")
    expect([[vim.fn.getline(90) == "90" and overview("~")]])
    eval("vim.cmd('edit!')")
    expect([[vim.fn.getline(90) == "draft" and not overview("~")]])
    eval([[
      api.nvim_buf_set_lines(0,0,1,false,{})
      api.nvim_buf_set_lines(0,220,220,false,{"inserted"})
    ]])
    expect([[overview("-") and overview("-") < 4 and overview("+") and overview("+") > 18]])
    eval("vim.cmd('ScrollViewDisable saved')")
    expect([[not overview("-") and not overview("+") and overview("*")]])
    eval("vim.cmd('ScrollViewEnable saved')")
    expect([[overview("-") and overview("+")]])
    assert.equals("1", vim.fn.readfile(plain)[1])
  end)

  it("updates on insert idle and retains the comparison after a failed write", function()
    start()
    local path = plain .. ".new"
    eval("vim.cmd.edit(...)", path)
    eval([[
      vim.o.updatetime = 60000
      api.nvim_buf_set_lines(0,0,-1,false,vim.tbl_map(tostring,vim.fn.range(1,300)))
    ]])
    expect([[overview("+") and not overview("~")]])
    eval("vim.cmd.write()")
    expect([[not overview("+") and overview("*")]])
    keys("120G")
    expect("vim.fn.line('.') == 120")
    keys("Aedit")
    expect([[vim.fn.mode() == 'i' and vim.fn.getline(120) == "120edit"]])
    eval([[api.nvim_exec_autocmds("CursorHoldI",{})]])
    expect([[overview("~") and vim.fn.mode() == 'i']])
    keys("<Esc>")
    expect("vim.fn.mode() == 'n'")
    -- Force a failed write instead of prompting to overwrite a read-only file.
    assert.is_false(eval([[
      vim.o.confirm = false
      vim.bo.readonly = true
      local ok = pcall(vim.cmd.write)
      vim.bo.readonly = false
      return ok
    ]]))
    assert.equals("120", vim.fn.readfile(path)[120])
    eval([[api.nvim_buf_set_lines(0,219,220,false,{"another"})]])
    expect([[overview("~") and overview("~") < 16 and vim.bo.modified]])
    assert.equals("120edit", eval("return vim.fn.getline(120)"))
  end)

  it("keeps the saved comparison with its file across splits, toggles and copy writes", function()
    start()
    expect_initial_diff()
    eval("vim.cmd.vsplit(...)", plain)
    expect("overview() and vim.b.gitsigns_status_dict == nil")
    keys(" wb")
    expect("not overview()")
    eval([[api.nvim_buf_set_lines(0,269,270,false,{"standalone"})]])
    keys(" wb")
    expect([[overview("~") and overview("~") > 20]])
    eval("vim.cmd.write(...)", root .. "/copy.txt")
    eval("vim.cmd.wincmd('p')")
    expect([[vim.b.gitsigns_status_dict and overview() and not overview("~")]])
    eval([[api.nvim_buf_set_lines(0,29,30,false,{"tracked"})]])
    expect([[overview("~") and overview("~") < 10]])
    eval("vim.cmd.wincmd('p')")
    expect([[overview("~") and overview("~") > 20]])
    assert.equals("270", vim.fn.readfile(plain)[270])
    eval("vim.cmd.write()")
    expect([[not overview("~") and overview("*") and overview("*") > 20]])
    eval("vim.cmd.wincmd('p')")
    expect([[overview("~") and overview("~") < 10 and vim.bo.modified]])
  end)

  it("keeps the viewport and star usable across repeated session restores", function()
    start()
    eval(
      [[
      local dir, file = ...
      vim.cmd.cd(dir)
      vim.cmd.edit(file)
      require("auto-session.config").root_dir = dir .. "/sessions/"
      session = require("auto-session")
    ]],
      fixture,
      plain
    )
    expect([[overview() and not vim.b.gitsigns_status_dict]])
    keys("270GAx<Esc>")
    expect([[vim.fn.getline(270) == "270x" and overview("~")]])
    eval("vim.cmd.write()")
    expect([[overview("*") and overview("*") > 20]])
    eval([[assert(session.save_session("overview"))]])
    for _, line in ipairs({ 30, 240 }) do
      eval([[
        local old = api.nvim_get_current_buf()
        assert(session.restore_session("overview"))
        assert(not api.nvim_buf_is_valid(old))
      ]])
      expect([[overview() and not vim.bo.modified]])
      keys(line .. "GAx<Esc>")
      expect([[overview("~")]])
      eval("vim.cmd.write()")
      expect(
        line == 30 and [[overview("*") and overview("*") < 8]]
          or [[overview("*") and overview("*") > 20]]
      )
    end
  end)

  local function fill_draft()
    eval([[api.nvim_buf_set_lines(0,0,-1,false,vim.tbl_map(tostring,vim.fn.range(1,300)))]])
  end

  it("tracks an empty draft named before typing through hiding, toggles and saveas", function()
    start()
    local path = plain .. ".new"
    eval("vim.cmd.enew(); vim.cmd.file(...)", path)
    fill_draft()
    expect([[overview("+") and not overview("~")]])
    eval("vim.cmd.write(...)", plain .. ".copy")
    eval("vim.cmd.edit(...)", plain)
    expect([[overview() and not overview("+") and not vim.bo.modified]])
    eval("vim.cmd.tabedit(...)", path)
    expect([[vim.bo.modified and overview("+")]])
    for _ = 1, 2 do
      keys(" wb")
      expect("not overview()")
      keys(" wb")
      expect([[overview("+")]])
    end
    -- Decline a real overwrite prompt before allowing a different saveas.
    eval(
      [[
      api.nvim_buf_set_lines(0,119,120,false,{"unsaved"})
      vim.o.confirm = true
      api.nvim_feedkeys("n","n",false)
      vim.cmd.saveas(...)
    ]],
      plain .. ".copy"
    )
    expect([[vim.bo.modified and overview("+") and overview("*")]])
    assert.equals("120", vim.fn.readfile(plain .. ".copy")[120])
    eval("vim.cmd.saveas(...)", plain .. ".saved")
    expect([[not vim.bo.modified and not overview("+") and overview("*")]])
    eval([[api.nvim_buf_set_lines(0,89,90,false,{"draft"})]])
    expect([[overview("~") and not overview("+")]])
    assert.is_nil(vim.uv.fs_lstat(path))
    assert.equals("90", vim.fn.readfile(plain .. ".saved")[90])
    assert.equals("unsaved", vim.fn.readfile(plain .. ".saved")[120])
  end)

  it("shows already typed lines as additions on naming, even with a missing parent", function()
    start()
    eval("vim.cmd.enew()")
    fill_draft()
    expect([[overview("*") and not overview("+")]])
    eval("vim.cmd.file(...)", plain .. ".missing/new.txt")
    -- No subsequent edit or cursor motion should be necessary.
    expect([[overview("+") and not overview("~")]])
    eval([[api.nvim_buf_set_lines(0,199,200,false,{"later"})]])
    expect([[overview("+") and overview("*") and overview("*") > 15]])
  end)

  it("retains a saved comparison when :file repeats the same name", function()
    start()
    eval("vim.cmd.edit(...)", plain)
    eval([[api.nvim_buf_set_lines(0,59,60,false,{"draft"})]])
    expect([[overview("~")]])
    -- BufFilePre and BufFilePost still fire. Require a new hunk after
    -- the command so a previously painted cell cannot satisfy the check.
    eval([[vim.cmd("file %"); api.nvim_buf_set_lines(0,219,219,false,{"added"})]])
    expect([[overview("~") and overview("+") and overview("+") > 15]])
    assert.equals("60", vim.fn.readfile(plain)[60])
  end)

  it("does not start a comparison by writing a clean renamed buffer to a copy", function()
    start()
    eval("vim.cmd.edit(...)", plain)
    eval("vim.cmd.file(...)", plain .. ".renamed")
    assert.is_false(eval("return vim.bo.modified"))
    eval("vim.cmd.write(...)", plain .. ".copy")
    eval([[api.nvim_buf_set_lines(0,199,200,false,{"later"})]])
    expect([[overview("*") and overview("*") > 15 and not overview("~") and not overview("+")]])
    assert.equals("200", vim.fn.readfile(plain .. ".copy")[200])
    assert.is_nil(vim.uv.fs_lstat(plain .. ".renamed"))
  end)

  it("does not mistake a dangling link opened by :edit for an empty file", function()
    local link = plain .. ".link"
    local linked, err = vim.uv.fs_symlink(plain .. ".missing", link)
    if not linked then
      assert.equals(1, vim.fn.has("win32"), err)
      return
    end
    start()
    eval("vim.cmd.edit(...)", link)
    fill_draft()
    eval([[api.nvim_buf_set_lines(0,199,200,false,{"later"})]])
    expect([[overview("*") and overview("*") > 15 and not overview("+")]])
    assert.is_nil(vim.uv.fs_stat(link))
  end)

  it("keeps the origin of drafts and reads across a late UI attachment", function()
    local renamed, existing, draft = plain .. ".renamed", plain .. ".existing", plain .. ".draft"
    vim.fn.writefile({ "do not replace" }, existing)
    start(nil, function()
      eval("vim.cmd.edit(...)", plain)
      eval("vim.cmd.file(...)", renamed)
      eval("vim.cmd.enew(); vim.cmd.file(...)", existing)
      eval("vim.cmd.enew()")
      fill_draft()
      eval("vim.cmd.file(...)", draft)
    end)
    expect([[overview("+") and vim.bo.modified]])
    eval("vim.cmd.buffer(...)", existing)
    fill_draft()
    eval([[api.nvim_buf_set_lines(0,199,200,false,{"typed"})]])
    expect([[overview("*") and overview("*") > 15 and not overview("+")]])
    eval("vim.cmd.buffer(...)", renamed)
    eval([[api.nvim_buf_set_lines(0,59,60,false,{"later"})]])
    expect([[overview("*") and overview("*") < 10 and not overview("~") and not overview("+")]])
    assert.equals("do not replace", vim.fn.readfile(existing)[1])
  end)

  it("bounds startup snapshots and tracks naming with the overview initially disabled", function()
    -- Exercise a real startup setting before Lazy evaluates the spec.
    local init = fixture .. "/init.lua"
    local prefs = fixture .. "/local.json"
    vim.fn.writefile({ '{"ui":{"scrollbar":false}}' }, prefs)
    vim.fn.writefile({
      "vim.go.loadplugins = true",
      "vim.g.treesitter_auto_install = false",
      "vim.g.config_local_file = " .. string.format("%q", prefs),
      "dofile(vim.env.NVIM_TEST_CONFIG .. '/init.lua')",
    }, init)
    local tall, wide = plain .. ".tall", plain .. ".wide"
    vim.fn.writefile(vim.fn["repeat"]({ "x" }, 20001), tall)
    local prefix = vim.fn["repeat"]({ "x" }, 300)
    vim.fn.writefile(
      vim.list_extend(prefix, vim.fn["repeat"]({ string.rep("x", 1000) }, 1001)),
      wide
    )
    start(init, function()
      -- UIEnter can occur after files were read. Both are below the
      -- config's large-file threshold but over a ScrollView limit.
      eval(
        [[
        for _, path in ipairs({...}) do
          vim.cmd.edit(path)
          assert(not vim.b.big_file)
        end
      ]],
        tall,
        wide
      )
    end)
    expect([[vim.fn.exists(":ScrollViewToggle") == 2 and not vim.g.scrollview_enabled]])
    eval("vim.cmd.enew()")
    fill_draft()
    eval("vim.cmd.file(...)", plain .. ".new")
    assert.is_false(eval("return overview() ~= nil"))
    keys(" wb")
    expect([[overview("+") and not overview("~")]])
    for _, path in ipairs({ tall, wide }) do
      eval("vim.cmd.buffer(...)", vim.fn.fnameescape(path))
      -- Reduce the file below both limits. A retained startup snapshot
      -- would now produce a deletion mark near the end of the file.
      eval([[api.nvim_buf_set_lines(0,300,-1,false,{})]])
      eval([[api.nvim_buf_set_lines(0,149,150,false,{"edited"})]])
      expect(
        [[overview() and overview("*") and overview("*") > 10 and not overview("-") and not overview("~")]]
      )
    end
  end)

  it("drops the old comparison on rename and waits for a read or successful write", function()
    start()
    eval("vim.cmd.edit(...)", plain)
    eval([[api.nvim_buf_set_lines(0,59,60,false,{"draft"})]])
    expect([[overview("~")]])
    eval("vim.cmd.file(...)", plain .. ".moved")
    expect([[vim.bo.modified and overview("*") and not overview("~") and not overview("+")]])
    eval("vim.cmd.write()")
    eval([[api.nvim_buf_set_lines(0,189,190,false,{"later"})]])
    expect([[overview("~") and overview("~") > 15 and not overview("+")]])
    eval("vim.cmd.file(...)", plain)
    expect([[vim.bo.modified and overview("*") and not overview("~") and not overview("+")]])
    assert.equals("60", vim.fn.readfile(plain)[60])
    eval("vim.cmd('edit!')")
    eval([[api.nvim_buf_set_lines(0,59,60,false,{"changed"})]])
    expect([[overview("~") and overview("~") < 10]])
  end)

  it("does not assume an existing or inaccessible name is empty", function()
    start()
    local function check(path)
      eval("vim.cmd.enew(); vim.cmd.file(...)", path)
      fill_draft()
      expect([[overview("*") and not overview("+") and not overview("~")]])
      eval("vim.cmd('bwipeout!')")
    end
    check(plain)
    check(vim.uri_from_fname(plain))
    local link = plain .. ".link"
    -- Windows runners may lack symlink privileges.
    local linked, err = vim.uv.fs_symlink(plain .. ".missing", link)
    if linked then
      check(link)
    else
      assert.equals(1, vim.fn.has("win32"), err)
    end
    eval([[
      local lstat = vim.uv.fs_lstat
      vim.uv.fs_lstat = function(path, ...)
        if path:match("%.denied$") then return nil, "permission denied", "EACCES" end
        return lstat(path, ...)
      end
    ]])
    check(plain .. ".denied")
  end)

  it("hands a newly named draft over to Git when the path exists only in the index", function()
    start()
    expect_initial_diff()
    eval("vim.cmd.bwipeout()")
    local path = root .. "/sample.txt"
    assert(vim.uv.fs_unlink(path))
    eval("vim.cmd.enew(); vim.cmd.file(...)", path)
    fill_draft()
    eval([[api.nvim_buf_set_lines(0,239,240,false,{"changed"})]])
    expect(
      [[(vim.b.gitsigns_status_dict or {}).changed == 1 and overview("~") and not overview("+")]]
    )
    eval([[vim.cmd("Gitsigns detach")]])
    expect(
      [[not vim.b.gitsigns_status_dict and overview("*") and not overview("~") and not overview("+")]]
    )
    assert.equals("changed", eval("return vim.fn.getline(240)"))
  end)

  it("keeps the active overview when a hidden file of the same type is large", function()
    start()
    expect_initial_diff()
    eval(
      [[
      local original = api.nvim_get_current_buf()
      local hidden = vim.fn.bufadd(...)
      vim.g.big_file_size = 10
      vim.fn.bufload(hidden)
      assert(vim.b[hidden].big_file and vim.bo[hidden].filetype == vim.bo.filetype)
      assert(api.nvim_get_current_buf() == original and not vim.b.big_file)
      vim.api.nvim_buf_set_lines(0, 89, 90, false, { "visible draft" })
    ]],
      plain
    )
    -- Require a new mark so a stale viewport cannot satisfy the check.
    expect([[overview() and overview("~")]])
    assert.equals("visible draft", eval("return vim.fn.getline(90)"))
  end)

  it("excludes panels and large files even when the same window and filetype are reused", function()
    start()
    -- Remove other sources of asynchronous refresh before changing only
    -- buftype. No BufEnter event will fire for this transition.
    expect_initial_diff()
    eval([[vim.cmd("Gitsigns detach")]])
    expect("vim.b.gitsigns_status_dict == nil and overview() ~= nil")
    eval("vim.bo.buftype='nofile'")
    expect("not overview()")
    eval("vim.bo.buftype=''")
    expect("overview() ~= nil")
    eval("vim.g.big_file_size=10; vim.cmd('edit!')")
    expect("vim.b.big_file and not overview()")
    eval("vim.g.big_file_size=100000; vim.cmd('edit!')")
    expect("not vim.b.big_file and overview() ~= nil")
    eval("vim.cmd.enew()")
    expect("not overview()")
  end)
end)
