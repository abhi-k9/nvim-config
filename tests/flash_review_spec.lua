-- Drive Flash's input loop across operator boundaries. A remote motion must
-- arrive after the pending operator has been re-established at its target.
describe("Flash motion ownership", function()
  local editor
  local function eval(code)
    return vim.rpcrequest(editor, "nvim_exec_lua", code, {})
  end
  local function keys(input)
    vim.rpcrequest(editor, "nvim_input", input)
  end
  local function expect(code)
    assert.is_true(
      vim.wait(4000, function()
        return eval(code)
      end, 15),
      code
    )
  end
  before_each(function()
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
      api = vim.api
      function reset()
        api.nvim_buf_set_lines(0,0,-1,false,{"zero","πππ 目标","foo","omega","omega"})
        api.nvim_win_set_cursor(0,{1,0})
        vim.fn.setreg("z","")
      end
      reset()
    ]])
  end)

  after_each(function()
    vim.fn.jobstop(editor)
    vim.fn.jobwait({ editor }, 5000)
  end)

  it("repeats the confirmed delete without a second prompt or a backward wrap", function()
    eval([[api.nvim_buf_set_lines(0,0,-1,false,{"ab cde","more: de","keep"})]])
    keys("dsd<CR>")
    expect([[return vim.fn.mode(1)=="n" and vim.fn.getline(1)=="e"]])
    keys("j0.")
    expect([[return vim.fn.mode(1)=="n" and vim.fn.getline(2)=="e"]])
    keys("j0.")
    expect([[return vim.fn.mode(1)=="n" and vim.fn.line(".")==3]])
    assert.same({ "e", "e", "keep" }, eval("return api.nvim_buf_get_lines(0,0,-1,false)"))
  end)

  it("selects the visible label after a pasted search scrolls the window", function()
    vim.rpcrequest(editor, "nvim_ui_attach", 102, 32, { rgb = true })
    eval([[
      local lines = {}
      for i=1,120 do lines[i] = (i==90 or i==94 or i==96) and "needle row" or "foo" end
      api.nvim_buf_set_lines(0,0,-1,false,lines)
      vim.cmd("normal! ggzt")
      function label()
        local pos=vim.fn.screenpos(0,94,7)
        return pos.row > 0 and vim.fn.screenstring(pos.row, pos.col):match("^%a$") or false
      end
    ]])
    keys("/<C-s>")
    expect([[return vim.fn.getcmdtype()=="/"]])
    vim.rpcrequest(editor, "nvim_paste", "needle", false, -1)
    expect([[return vim.fn.getcmdline()=="needle" and label()]])
    keys(eval("return label()"))
    expect([[return vim.fn.mode(1)=="n" and vim.fn.line(".")==94 and vim.fn.col(".")==1]])
  end)

  it("respects counts and UTF-8 byte columns and cancels a pending delete", function()
    keys("s目<CR>")
    expect([[return vim.fn.line(".")==2 and vim.fn.col(".")==8]])
    keys("2som<CR>")
    expect([[return vim.fn.line(".")==5]])
    local tick = eval("return vim.b.changedtick")
    keys("dsfoo<Esc>")
    expect([[return vim.fn.mode(1)=="n" and vim.fn.line(".")==5]])
    assert.equals(tick, eval("return vim.b.changedtick"))
    assert.equals("", eval([[return vim.fn.maparg("f","n")]]))
    assert.is_true(eval([[return vim.fn.maparg("gza","n")~=""]]))
  end)

  it("yanks the selected range and returns from a remote word motion", function()
    keys('vsom<CR>"zy')
    expect([[return vim.fn.getreg("z")=="zero\nπππ 目标\nfoo\no"]])
    eval("reset()")
    keys('"zyrom<CR>')
    expect([[return vim.fn.mode(1)=="no" and vim.fn.line(".")==4]])
    keys("iw")
    expect([[return vim.fn.getreg("z")=="omega" and vim.fn.line(".")==1]])
  end)
end)
