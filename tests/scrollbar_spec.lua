-- Attach a real UI so ScrollView initializes through the shipped Lazy event.
-- Look at rendered cells rather than its sign registry or cached hunk tables.
describe("right-hand file overview", function()
  local editor, root, env
  local function eval(code, ...)
    return vim.rpcrequest(editor, "nvim_exec_lua", code, { ... })
  end
  local function keys(input)
    vim.rpcrequest(editor, "nvim_input", input)
  end
  local function expect(condition)
    local ok = vim.wait(5000, function()
      return eval("return " .. condition)
    end, 20)
    if not ok then
      error(condition .. " | " .. eval([[
        return vim.inspect({error=vim.v.errmsg, change=overview("~"), status=vim.b.gitsigns_status_dict,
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
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    local lines = {}
    for i = 1, 300 do
      lines[i] = tostring(i)
    end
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

    editor = vim.fn.jobstart({
      vim.v.progpath,
      "--embed",
      "--headless",
      "--noplugin",
      "-i",
      "NONE",
      "-u",
      "tests/child_init.lua",
    }, { rpc = true })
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
    vim.rpcrequest(editor, "nvim_ui_attach", 92, 32, { rgb = true })
    eval("vim.cmd.edit(...)", root .. "/sample.txt")
    expect("overview() ~= nil")
  end)

  after_each(function()
    if editor then
      vim.fn.jobstop(editor)
      vim.fn.jobwait({ editor }, 5000)
    end
    for key, value in pairs(env) do
      vim.env[key] = value or nil
    end
    vim.fn.delete(root, "rf")
  end)

  it("clears the unstaged mark on staging and detach, retaining the unsaved edit", function()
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

  it("excludes panels and large files even when the same window and filetype are reused", function()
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
