-- Exercise WinResized in the main loop of the real config. Headless -l
-- alone doesn't deliver the same resize events as an attached UI.
local rpc = dofile("tests/fixtures/embedded.lua")

describe("debugger layout changes in an attached UI", function()
  local editor, root
  local function eval(code)
    return rpc.eval(editor, code)
  end
  local function wait_for(code)
    if not rpc.wait_for(editor, code, 3000, 10) then
      local state = eval([[
        local windows = {}
        for _,win in ipairs(api.nvim_tabpage_list_wins(0)) do
          windows[#windows+1] = {win, vim.bo[api.nvim_win_get_buf(win)].ft, api.nvim_win_get_width(win),
            api.nvim_win_get_height(win), api.nvim_win_get_cursor(win)}
        end
        return {api.nvim_get_current_win(), vim.o.cmdheight, windows}
      ]])
      error(code .. " " .. vim.inspect(state))
    end
  end

  before_each(function()
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    vim.fn.writefile({ "first", "second" }, root .. "/one.txt")
    editor = rpc.start({
      vim.v.progpath,
      "--embed",
      "--noplugin",
      "--cmd",
      "let g:tooling_reminder_days = 0",
      "-n",
      "-i",
      "NONE",
      "-u",
      vim.fs.abspath("tests/child_init.lua"),
      "one.txt",
    }, { cwd = root, env = { NVIM_OFFLINE = "1" } })
    vim.rpcrequest(editor.id, "nvim_ui_attach", 120, 42, { rgb = true })
    assert(rpc.wait_for(editor, "return vim.v.vim_did_enter == 1", 5000, 10))
    eval([=[
      api = vim.api
      assert(not package.loaded.dapui)
      file = api.nvim_get_current_win()
      api.nvim_win_set_cursor(file, {2, 3})
      require('lazy').load({ plugins = { 'nvim-dap-ui' } })
      ui = require('dapui')
      ui.elements.watches.add("counter")
      -- Let the opening resize and Bufferline's startup changes settle
      -- before sending a separate, intentional resize over RPC.
      api.nvim_create_autocmd("SafeState", {
        once = true,
        callback = function() ready = true end,
      })
      ui.open()
      layouts = require('dapui.windows').layouts
      side, tray = layouts[1].opened_wins, layouts[2].opened_wins
      function sizes()
        local width = api.nvim_win_get_width
        return {width(side[1]), width(file), width(tray[2]), api.nvim_win_get_height(tray[2])}
      end
      function matches(...)
        return vim.deep_equal(sizes(), {...})
      end
      ids = vim.deepcopy({side, tray})
      bar = vim.wo[tray[1]].winbar
      height = vim.o.cmdheight
    ]=])
    wait_for("return ready and matches(40,79,39,10)")
  end)
  after_each(function()
    rpc.stop(editor)
    editor = nil
    vim.fn.delete(root, "rf")
  end)

  it("keeps the same panes, watch, toolbar and file cursor across tree toggles", function()
    for _ = 1, 3 do
      eval([=[vim.cmd("Neotree show left")]=])
      wait_for([[
        for _,win in ipairs(api.nvim_tabpage_list_wins(0)) do
          local buf = api.nvim_win_get_buf(win)
          if vim.bo[buf].filetype == "neo-tree" then
            return vim.fn.match(api.nvim_buf_get_lines(buf,0,-1,false), "one.txt") >= 0
              and matches(40,46,23,10)
          end
        end
      ]])
      eval([=[vim.cmd("Neotree close")]=])
      wait_for("return matches(40,79,39,10)")
    end
    eval([=[
      assert(file == api.nvim_get_current_win())
      assert(vim.deep_equal({2,3}, api.nvim_win_get_cursor(file)))
      assert(bar ~= "" and bar == vim.wo[tray[1]].winbar)
      assert(height == vim.o.cmdheight)
      assert(vim.deep_equal(ids, {layouts[1].opened_wins, layouts[2].opened_wins}))
      local lines = api.nvim_buf_get_lines(api.nvim_win_get_buf(side[4]), 0, -1, false)
      assert(table.concat(lines, " "):find("counter", 1, true))
    ]=])
  end)

  it("keeps an existing Neo-tree beside a file and a fixed bottom split", function()
    eval([[
      ui.close()
      vim.cmd("Neotree show left")
    ]])
    wait_for([[
      for _,win in ipairs(api.nvim_tabpage_list_wins(0)) do
        local buf = api.nvim_win_get_buf(win)
        if vim.bo[buf].filetype == "neo-tree" then
          tree = win
          return vim.fn.match(api.nvim_buf_get_lines(buf,0,-1,false), "one.txt") >= 0
            and api.nvim_win_get_width(tree) == 32
        end
      end
    ]])
    eval([[
      api.nvim_set_current_win(file)
      vim.cmd("belowright 6split")
      bottom = api.nvim_get_current_win()
      vim.wo[bottom].winfixheight = true
      vim.wo[bottom].winfixwidth = true
      api.nvim_set_current_win(file)
      function nested(explorer, editor_width)
        return api.nvim_get_current_win() == file and vim.wo[tree].winfixwidth
          and api.nvim_win_get_width(tree) == explorer
          and api.nvim_win_get_width(file) == editor_width
          and api.nvim_win_get_width(bottom) == editor_width
          and api.nvim_win_get_height(bottom) == 6
          and api.nvim_win_get_buf(bottom) == api.nvim_win_get_buf(file)
          and vim.deep_equal(api.nvim_win_get_cursor(file), {2,3})
          and vim.o.cmdheight == height
      end
    ]])
    wait_for("return nested(32,87)")
    local function opened(width, columns)
      -- Allow for the 40-column sidebar and two vertical separators.
      wait_for(
        ("return vim.o.columns == %d and api.nvim_win_get_height(tray[2]) == 10 and nested(%d,%d)"):format(
          columns,
          width,
          columns - width - 42
        )
      )
    end
    eval("ui.toggle(); tray = layouts[2].opened_wins")
    opened(32, 120)
    -- Queue both requests before polling. The grid can grow before WinResized
    -- reports the manual edit, while DAP still remembers the old 32 columns.
    vim.rpcnotify(editor.id, "nvim_exec_lua", "api.nvim_win_resize(tree, 34, -1)", {})
    vim.rpcrequest(editor.id, "nvim_ui_try_resize", 180, 54)
    opened(34, 180)
    vim.rpcrequest(editor.id, "nvim_ui_try_resize", 120, 42)
    opened(34, 120)

    eval("api.nvim_win_resize(tree, 36, -1)")
    opened(36, 120)
    for _, screen in ipairs({ { 180, 54 }, { 120, 42 } }) do
      vim.rpcrequest(editor.id, "nvim_ui_try_resize", unpack(screen))
      opened(36, screen[1])
    end
    eval("ui.toggle()")
    wait_for("return nested(36,83)")
    eval("ui.toggle(); tray = layouts[2].opened_wins")
    opened(36, 120)
    eval("ui.toggle()")
    wait_for("return nested(36,83)")
  end)

  it("keeps horizontal tools, editor splits and zoom independent of DAP", function()
    eval([[
      vim.fn.setqflist({{bufnr=api.nvim_get_current_buf(), lnum=1, col=1, text="test issue"}})
      vim.cmd("copen")
    ]])
    wait_for('return vim.bo.filetype == "qf" and matches(40,79,39,10)')
    eval([[vim.cmd("cclose")]])
    wait_for("return matches(40,79,39,10)")
    eval([[vim.cmd("Trouble qflist open")]])
    wait_for('return vim.bo.filetype == "trouble" and matches(40,79,39,10)')
    eval([[vim.cmd("Trouble qflist close")]])
    wait_for("return matches(40,79,39,10)")
    eval([[
      vim.cmd("botright 6new")
      term = api.nvim_get_current_win()
      api.nvim_open_term(0, {})
      vim.wo.winfixheight = true
    ]])
    wait_for('return vim.bo.buftype == "terminal" and matches(40,79,39,10)')
    eval("api.nvim_win_close(term, true)")
    wait_for("return matches(40,79,39,10)")
    eval([[
      api.nvim_set_current_win(file)
      vim.cmd("vsplit")
      vim.cmd("split")
      vim.cmd("wincmd =")
    ]])
    wait_for("return sizes()[1] == 40 and sizes()[3] == 39")
    eval([[vim.cmd.close(); vim.cmd.close(); api.nvim_set_current_win(file)]])
    wait_for("return matches(40,79,39,10)")
    eval([[zoom = vim.fn.maparg("<Space>wm", "n", false, true).callback; zoom()]])
    wait_for("return sizes()[2] > 100")
    eval("zoom()")
    wait_for("return matches(40,79,39,10)")
  end)

  it("keeps the previous preference when a pane closes and changes size in one turn", function()
    eval([[
      api.nvim_win_close(side[3], true)
      api.nvim_win_resize(side[1], 47, -1)
      assert(api.nvim_win_get_width(side[1]) == 47)
      local hooks = require("config.session_panels")()
      hooks.close()
      hooks.complete({success = false})
      side, tray = layouts[1].opened_wins, layouts[2].opened_wins
    ]])
    wait_for("return not api.nvim_win_is_valid(side[3]) and matches(40,79,39,10)")
  end)

  it("returns to Watches after saving with a hidden pane and a pending resize", function()
    eval([=[
      local config = require("auto-session.config")
      config.root_dir = vim.fn.getcwd() .. "/sessions/"
      local watch = side[4]
      watchbuf = api.nvim_win_get_buf(watch)
      api.nvim_win_close(side[3], true)
      api.nvim_set_current_win(watch)
      -- Let WinClosed's structural repair finish before the user's next
      -- input. The resize and the save below still run in the same turn.
      vim.schedule(function() pane_closed = true end)
    ]=])
    wait_for("return pane_closed and not api.nvim_win_is_valid(side[3])")
    eval([=[
      local watch = api.nvim_get_current_win()
      api.nvim_win_resize(side[1], 47, -1)
      local session = require("auto-session")
      assert(session.save_session("WithWatch"))
      assert(not api.nvim_win_is_valid(watch))
      function recovered()
        side, tray = layouts[1].opened_wins, layouts[2].opened_wins
        return api.nvim_get_current_win() == side[4] and api.nvim_get_current_buf() == watchbuf
          and not api.nvim_win_is_valid(side[3])
          and vim.fn.match(api.nvim_buf_get_lines(watchbuf,0,-1,false),"counter") >= 0
          and api.nvim_win_get_width(side[1]) == 47 and api.nvim_win_get_height(tray[2]) == 10
          and vim.wo[tray[1]].winbar == bar and bar ~= ""
          and vim.deep_equal({2,3}, api.nvim_win_get_cursor(file)) and height == vim.o.cmdheight
      end
    ]=])
    wait_for("return recovered()")
    eval([=[
      local config = require("auto-session.config")
      local extra = config.save_extra_data
      config.save_extra_data = function() error("injected companion failure") end
      -- Avoid a hit-enter prompt for the intentional error in this UI.
      local notify, errors = vim.notify, {}
      vim.notify = function(message, level)
        if level == vim.log.levels.ERROR then errors[#errors+1] = message end
      end
      local ok, saved = pcall(require("auto-session").save_session, "Failed")
      config.save_extra_data, vim.notify = extra, notify
      assert(ok and saved == false and vim.fn.filereadable(config.root_dir .. "Failed.vim") == 1)
      assert(#errors == 1 and errors[1]:find("injected companion failure", 1, true))
    ]=])
    wait_for("return recovered()")
  end)

  it("keeps addressed resizes through grid changes and a failed save", function()
    eval([=[api.nvim_win_resize(side[1], 48, -1)]=])
    wait_for("return matches(48,71,35,10)")
    eval([=[api.nvim_win_resize(tray[2], 28, 12)]=])
    -- The API resize is synchronous. Its WinResized handler runs later.
    wait_for("return matches(48,71,28,12) and layouts[2].area_state.size == 12")
    -- Bufferline takes a row without a terminal resize. It can hide and
    -- show again while Neovim is changing tabs.
    eval([[vim.cmd("edit two.txt")]])
    wait_for("return vim.o.showtabline == 2 and matches(48,71,28,12)")
    eval([[vim.cmd.tabnew()]])
    wait_for("return vim.o.showtabline == 0")
    eval([[vim.cmd.tabclose()]])
    wait_for("return vim.o.showtabline == 2 and matches(48,71,28,12)")
    -- The tray shares the grid minus the sidebar and two separators.
    for _, screen in ipairs({ { 190, 55 }, { 70, 26 }, { 120, 42 } }) do
      vim.rpcrequest(editor.id, "nvim_ui_try_resize", unpack(screen))
      wait_for(
        ("return vim.o.columns == %d and matches(48,%d,%d,12)"):format(
          screen[1],
          screen[1] - 49,
          math.floor((screen[1] - 50) * 0.4 + 0.5)
        )
      )
    end
    eval([=[
      local hooks = require("config.session_panels")()
      hooks.close()
      hooks.complete({success = false})
      side, tray = layouts[1].opened_wins, layouts[2].opened_wins
    ]=])
    wait_for("return matches(48,71,28,12)")
  end)
end)
