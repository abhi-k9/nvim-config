-- Drive Flash's input loop across operator boundaries. A remote motion must
-- arrive after the pending operator has been re-established at its target.
local rpc = dofile("tests/fixtures/embedded.lua")
describe("Flash motion ownership", function()
  local editor
  local function eval(code, ...)
    return rpc.eval(editor, code, ...)
  end
  local function keys(input)
    rpc.keys(editor, input)
  end
  local function expect(code)
    return assert(rpc.wait_for(editor, code, 4000, 15), code)
  end
  before_each(function()
    -- A Blink download warning can take the next label as hit-enter input.
    -- Exercise the real mappings with the installed matcher or its Lua fallback.
    editor = rpc.start({
      vim.v.progpath,
      "--embed",
      "--headless",
      "--noplugin",
      "-i",
      "NONE",
      "-u",
      "tests/child_init.lua",
    }, { env = { NVIM_OFFLINE = "1" } })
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
    rpc.stop(editor)
    editor = nil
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
    vim.rpcrequest(editor.id, "nvim_ui_attach", 102, 32, { rgb = true })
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
    assert.is_true(vim.rpcrequest(editor.id, "nvim_paste", "needle", false, -1))
    keys(expect([[return vim.fn.getcmdline()=="needle" and label()]]))
    expect([[return vim.fn.mode(1)=="n" and vim.fn.line(".")==94 and vim.fn.col(".")==1]])
  end)

  it("respects counts and UTF-8 byte columns and cancels a pending delete", function()
    keys("s目<CR>")
    expect([[return vim.fn.line(".")==2 and vim.fn.col(".")==8]])
    keys("2som<CR>")
    expect([[return vim.fn.line(".")==5]])
    local tick = eval("return vim.b.changedtick")
    -- The cursor and mode already match the final state before nvim_input.
    eval([[api.nvim_create_autocmd("ModeChanged", {pattern="n:no", once=true,
      callback=function() deleting = vim.v.operator == "d" end})]])
    keys("dsfoo<Esc>")
    expect([[return deleting and vim.fn.mode(1)=="n" and vim.fn.line(".")==5]])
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

  it("jumps to the other split using its displayed label for the same match", function()
    vim.rpcrequest(editor.id, "nvim_ui_attach", 102, 32, { rgb = true })
    eval([[
      api.nvim_buf_set_lines(0,0,-1,false,{"top","needle here"})
      target = api.nvim_get_current_win()
      vim.cmd.vsplit()
      origin = api.nvim_get_current_win()
      function label(win)
        local pos = vim.fn.screenpos(win, 2, 7)
        return pos.row > 0 and vim.fn.screenstring(pos.row, pos.col):match("^%a$")
      end
    ]])
    keys("sneedle")
    keys(expect([[
      local first, second = label(origin), label(target)
      return first and first ~= second and second
    ]]))
    expect([[return api.nvim_get_current_win()==target and vim.fn.mode(1)=="n"]])
    assert.same({ 2, 0 }, eval("return api.nvim_win_get_cursor(target)"))
    assert.same({ 1, 0 }, eval("return api.nvim_win_get_cursor(origin)"))
  end)

  it("uses the other split's inline Treesitter key for a remote yank", function()
    vim.rpcrequest(editor.id, "nvim_ui_attach", 112, 32, { rgb = true })
    eval([[
      vim.bo.filetype = "lua"
      api.nvim_buf_set_lines(0,0,-1,false,{"local needle_value = 42"})
      target = api.nvim_get_current_win()
      vim.cmd.vsplit()
      origin = api.nvim_get_current_win()
      api.nvim_create_autocmd("TextYankPost", {once=true, callback=function()
        yanked_in = api.nvim_get_current_win()
      end})
      function inline_key(win)
        local p, cells = vim.fn.win_screenpos(win), {}
        for col=p[2],p[2]+api.nvim_win_get_width(win)-1 do
          cells[#cells+1] = vim.fn.screenstring(p[1],col)
        end
        return table.concat(cells):match("needle_value(%a) = 42")
      end
    ]])
    keys('"zyRneedle')
    keys(expect([[
      local first, second = inline_key(origin), inline_key(target)
      return first and first ~= second and second
    ]]))
    expect([[return api.nvim_get_current_win()==origin and vim.fn.getreg("z")=="needle_value"]])
    assert.equals(eval("return target"), eval("return yanked_in"))
  end)

  local function split_target()
    vim.rpcrequest(editor.id, "nvim_ui_attach", 102, 32, { rgb = true })
    eval([[
      api.nvim_buf_set_lines(0,0,-1,false,{"foo bar"})
      target = api.nvim_get_current_win()
      vim.cmd("new")
      origin = api.nvim_get_current_win()
      function label()
        local pos = vim.fn.screenpos(target, 1, 3)
        return pos.row > 0 and vim.fn.screenstring(pos.row, pos.col):match("^[a-zA-Z]$") or false
      end
    ]])
  end

  local function remote(operator)
    keys(operator .. "rfo")
    keys(expect([[
      local key = label()
      return require("flash").prompt():sub(-2)=="fo" and key~="o" and key
    ]]))
    expect([[return api.nvim_get_current_win()==target and vim.fn.mode(1)=="no"]])
  end

  it("cancels a pending delete if the target split changes buffers", function()
    split_target()
    remote("d")
    eval([[
      saved = api.nvim_win_get_buf(target)
      replacement = api.nvim_create_buf(true, false)
      api.nvim_buf_set_lines(replacement, 0, -1, false, {"unrelated draft"})
      api.nvim_win_set_buf(target, replacement)
    ]])
    expect([[return vim.fn.mode(1)=="n"]])
    assert.same({ "foo bar" }, eval("return api.nvim_buf_get_lines(saved, 0, -1, false)"))
    assert.same(
      { "unrelated draft" },
      eval("return api.nvim_buf_get_lines(replacement, 0, -1, false)")
    )
    assert.is_true(eval("return vim.bo[replacement].modified"))
  end)

  it("leaves a replacement origin's cursor alone after a remote change", function()
    split_target()
    remote("c")
    keys("iwnew")
    expect([[return vim.fn.mode(1)=="i" and vim.fn.getline(1)=="new bar"]])
    eval([[
      local draft = api.nvim_create_buf(true, false)
      api.nvim_buf_set_lines(draft, 0, -1, false, {"one","two","three","keep"})
      api.nvim_win_set_buf(origin, draft)
      api.nvim_win_set_cursor(origin, {4,2})
    ]])
    keys("<Esc>")
    expect([[return vim.fn.mode(1)=="n"]])
    -- A subsequent native motion must still run in the target window.
    keys("0")
    expect([[return api.nvim_get_current_win()==target and vim.fn.col(".")==1]])
    assert.same({ 4, 2 }, eval("return api.nvim_win_get_cursor(origin)"))
    assert.equals("new bar", eval("return vim.fn.getline(1)"))
  end)

  it("keeps implicit and explicit clipboard yanks distinct across splits", function()
    split_target()
    eval([[
      local clips = {}
      local provider = { name = "test", copy = {}, paste = {} }
      for _, reg in ipairs({ "+", "*" }) do
        provider.copy[reg] = function(lines, kind) clips[reg] = { lines, kind } end
        provider.paste[reg] = function() return clips[reg] or { { "" }, "v" } end
      end
      vim.g.clipboard = provider
      vim.g.loaded_clipboard_provider = nil
      vim.cmd("runtime autoload/provider/clipboard.vim")
      vim.o.clipboard = "unnamedplus"
      function seed()
        vim.fn.setreg("0", "sentinel")
        vim.fn.setreg("+", "before")
      end
    ]])
    for _, prefix in ipairs({ "", '"+' }) do
      eval("seed()")
      keys("<C-w>w" .. prefix .. "yiw")
      expect([[return api.nvim_get_current_win()==target and vim.fn.getreg("+")=="foo"]])
      local native = eval([[return vim.fn.getreg("0")]])
      assert.equals(prefix == "" and "foo" or "sentinel", native)
      keys("<C-w>w")
      expect([[return api.nvim_get_current_win()==origin]])
      eval("seed()")
      remote(prefix .. "y")
      keys("iw")
      expect([[return api.nvim_get_current_win()==origin and vim.fn.getreg("+")=="foo"]])
      assert.equals(native, eval([[return vim.fn.getreg("0")]]))
    end
  end)

  it("cancels a remote delete and keeps native character searches in macros", function()
    split_target()
    eval([[api.nvim_buf_set_lines(0,0,-1,false,{"a:b","keep","c:d"})]])
    remote("d")
    keys("<C-c>")
    expect([[return api.nvim_get_current_win()==origin and vim.fn.mode(1)=="n"]])
    assert.equals(
      "foo bar",
      eval("return api.nvim_buf_get_lines(api.nvim_win_get_buf(target),0,1,false)[1]")
    )
    keys("qaf:xq")
    expect([[return vim.fn.reg_recording()=="" and vim.fn.getline(1)=="ab"]])
    -- Failed f: stops the macro before x, even with a colon on the next line.
    keys("j0@a")
    expect([[return vim.fn.line(".")==2 and vim.fn.reg_executing()==""]])
    keys("j0@a")
    expect([[return vim.fn.getline(3)=="cd"]])
    assert.same({ "ab", "keep", "cd" }, eval("return api.nvim_buf_get_lines(0,0,-1,false)"))
  end)

  it("finishes a remote Treesitter yank before returning to the origin", function()
    split_target()
    eval([[
      local buf = api.nvim_win_get_buf(target)
      api.nvim_buf_set_lines(buf,0,-1,false,{"local foo = 123"})
      vim.bo[buf].filetype = "lua"
      api.nvim_win_set_cursor(target,{1,6})
      function node_label()
        local state = require("flash.repeat")._states["treesitter-search"]
        for _, match in ipairs(state and state.results or {}) do
          if match.node and match.node:type()=="identifier" then return match.label end
        end
      end
    ]])
    keys('"ayRfo')
    keys(expect([[return node_label()]]))
    expect(
      [[return api.nvim_get_current_win()==origin and vim.fn.getreg("a")=="foo" and vim.fn.mode(1)=="n"]]
    )
    keys("<C-w>w")
    expect([[return api.nvim_get_current_win()==target]])
    keys('"byS<CR>')
    expect([[return vim.fn.getreg("b")=="foo"]])
  end)
end)
