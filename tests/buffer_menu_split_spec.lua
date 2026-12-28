describe("buffer menu split placement", function()
  local options, original_equalalways, original_splitright, original_splitbelow
  local editor, fixture_tab, panel, file, scratch

  before_each(function()
    original_equalalways, original_splitright, original_splitbelow =
      vim.o.equalalways, vim.o.splitright, vim.o.splitbelow
    vim.o.equalalways, vim.o.splitright, vim.o.splitbelow = false, true, true
    vim.cmd.tabnew()
    fixture_tab = vim.api.nvim_get_current_tabpage()
    editor = vim.api.nvim_get_current_win()
    file = vim.api.nvim_get_current_buf()
    vim.cmd("vsplit")
    panel = vim.api.nvim_get_current_win()
    scratch = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_win_set_buf(panel, scratch)
    vim.bo[scratch].filetype = "neo-tree"
    vim.api.nvim_win_resize(panel, 20, -1)
    for _, spec in ipairs(dofile(vim.fn.getcwd() .. "/lua/plugins/ui.lua")) do
      if spec[1] == "abhi-k9/bufferline.nvim" then options = spec.opts().options end
    end
  end)

  after_each(function()
    vim.api.nvim_set_current_tabpage(fixture_tab)
    vim.cmd("tabclose!")
    for _, buf in ipairs({ file, scratch }) do
      if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_delete(buf, { force = true }) end
    end
    vim.o.equalalways, vim.o.splitright, vim.o.splitbelow =
      original_equalalways, original_splitright, original_splitbelow
  end)

  it("routes mouse and picker navigation out of the focused sidebar", function()
    local api = vim.api
    local saved = vim.ui.select
    local ok, err = pcall(function()
      options.left_mouse_command(file)
      assert.equals(editor, api.nvim_get_current_win())
      assert.equals(scratch, api.nvim_win_get_buf(panel))
      api.nvim_set_current_win(panel)
      local called = false
      vim.ui.select = function(items, _, choose)
        for _, item in ipairs(items) do
          if item.id == file then
            called = true
            return choose(item)
          end
        end
      end
      vim.cmd.BufferLineSelect()
      assert.is_true(called)
      assert.equals(editor, api.nvim_get_current_win())
      assert.equals(scratch, api.nvim_win_get_buf(panel))
    end)
    vim.ui.select = saved
    assert.is_true(ok, tostring(err))
  end)

  it("cancels navigation if WinEnter repurposes the chosen editor", function()
    local draft = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_create_autocmd("WinEnter", {
      once = true,
      callback = function()
        vim.api.nvim_set_current_buf(draft)
        vim.api.nvim_buf_set_lines(draft, 0, -1, false, { "new work" })
      end,
    })
    local opened = require("config.bufferline").open(file)
    local visible = vim.api.nvim_win_get_buf(editor)
    vim.api.nvim_buf_delete(draft, { force = true })
    assert.is_false(opened)
    assert.equals(draft, visible)
  end)

  it("keeps the filename suffix and last action reachable on a small screen", function()
    local columns, lines = vim.o.columns, vim.o.lines
    vim.o.columns, vim.o.lines = 40, 10
    vim.api.nvim_buf_set_name(file, vim.fn.tempname() .. "/" .. string.rep("界", 42) .. ".cpp")
    options.right_mouse_command(file, "cursor")
    local menu = vim.api.nvim_win_get_config(0)
    local rows = vim.o.lines - vim.o.cmdheight
    vim.api.nvim_feedkeys(vim.keycode("G"), "nx", false)
    local last = vim.api.nvim_get_current_line()
    vim.cmd.normal("q")
    vim.o.columns, vim.o.lines = columns, lines
    assert.is_true(menu.width + menu.col + 2 <= 40)
    assert.is_true(menu.height + menu.row + 2 <= rows)
    assert.is_true(vim.fn.strdisplaywidth(menu.title[1][1]) <= menu.width)
    assert.matches("界%.cpp ", menu.title[1][1])
    assert.matches("8%. Close others", last)
    assert.equals(panel, vim.api.nvim_get_current_win())
  end)

  local function pick(index)
    options.right_mouse_command(file, "cursor")
    local action = vim.fn.maparg(tostring(index), "n", false, true).callback
    assert.equals("function", type(action))
    action()
    assert.is_true(vim.wait(1000, function()
      return vim.api.nvim_get_current_buf() == file
    end))
    assert.equals(3, #vim.api.nvim_tabpage_list_wins(fixture_tab))
    assert.is_not.equals(editor, vim.api.nvim_get_current_win())
    assert.equals(file, vim.api.nvim_win_get_buf(editor))
  end

  it("opens vertical splits beside the file instead of inside the focused panel", function()
    pick(1)
    local split = vim.api.nvim_get_current_win()
    assert.equals(vim.api.nvim_win_get_position(editor)[1], vim.api.nvim_win_get_position(split)[1])
    assert.is_not.equals(panel, split)
    assert.equals(file, vim.api.nvim_win_get_buf(split))
    assert.is_true(
      vim.api.nvim_win_get_position(split)[2] < vim.api.nvim_win_get_position(panel)[2]
    )
    assert.equals(20, vim.api.nvim_win_get_width(panel))
  end)

  it("opens horizontal splits in the file area and leaves the panel full height", function()
    local height = vim.api.nvim_win_get_height(panel)
    pick(2)
    local split = vim.api.nvim_get_current_win()
    assert.equals(file, vim.api.nvim_win_get_buf(split))
    assert.is_true(
      vim.api.nvim_win_get_position(split)[2] < vim.api.nvim_win_get_position(panel)[2]
    )
    assert.equals(vim.api.nvim_win_get_position(editor)[2], vim.api.nvim_win_get_position(split)[2])
    assert.equals(height, vim.api.nvim_win_get_height(panel))
  end)

  it("leaves a repurposed menu window intact when opening another menu", function()
    options.right_mouse_command(file, "cursor")
    local win = vim.api.nvim_get_current_win()
    local replacement = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_cmd(
      { cmd = "buffer", args = { tostring(replacement) }, mods = { noautocmd = true } },
      {}
    )
    vim.api.nvim_set_current_win(panel)
    options.right_mouse_command(file, "cursor")
    local intact = vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == replacement
    vim.api.nvim_win_close(0, true)
    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
    vim.api.nvim_buf_delete(replacement, { force = true })
    assert.is_true(intact)
  end)

  local function queued_action(key)
    options.right_mouse_command(file, "cursor")
    local action = vim.fn.maparg(key or "1", "n", false, true).callback
    local schedule, pending = vim.schedule
    vim.schedule = function(callback)
      pending = callback
    end
    local ok, err = pcall(action)
    vim.schedule = schedule
    assert.is_true(ok, tostring(err))
    assert.is_function(pending)
    return pending
  end

  it("cancels an older queued action without stealing a new menu's focus", function()
    local pending = queued_action()
    options.right_mouse_command(file, "cursor")
    local menu = vim.api.nvim_get_current_win()
    pending()
    assert.equals(menu, vim.api.nvim_get_current_win())
    assert.equals(3, #vim.api.nvim_tabpage_list_wins(fixture_tab))
    vim.cmd.normal("q")
  end)

  it("keeps a newer keyboard menu in charge after options are evaluated again", function()
    local pending = queued_action()
    for _, spec in ipairs(dofile("lua/plugins/ui.lua")) do
      if spec[1] == "abhi-k9/bufferline.nvim" then spec.opts() end
    end
    vim.api.nvim_set_current_win(editor)
    vim.api.nvim_feedkeys(vim.g.mapleader .. "bm", "xt", false)
    local menu = vim.api.nvim_get_current_win()
    assert.are_not.equal("", vim.api.nvim_win_get_config(menu).relative)
    pending()
    assert.equals(menu, vim.api.nvim_get_current_win())
    assert.equals(3, #vim.api.nvim_tabpage_list_wins(fixture_tab))
    vim.cmd.normal("q")
  end)

  it("cancels a queued split if the source window was reused", function()
    local pending = queued_action()
    vim.api.nvim_win_set_buf(panel, file)
    vim.api.nvim_set_current_win(editor)
    pending()
    assert.equals(editor, vim.api.nvim_get_current_win())
    assert.equals(2, #vim.api.nvim_tabpage_list_wins(fixture_tab))
  end)

  it("does not undo a pin applied while the menu action was queued", function()
    local line = require("bufferline")
    assert.is_false(line.is_pinned(file))
    local pending = queued_action("6")
    line.toggle_pin(file)
    pending()
    assert.is_true(line.is_pinned(file))
    line.toggle_pin(file)
  end)

  it("uses the live close handler for a queued menu action", function()
    local pending = queued_action("7")
    local active = require("bufferline.config").get().options
    local saved, called = active.close_command, nil
    active.close_command = function(id)
      called = id
    end
    local ok, err = pcall(pending)
    active.close_command = saved
    assert.is_true(ok, tostring(err))
    assert.equals(file, called)
    assert.is_true(vim.api.nvim_buf_is_valid(file))
  end)

  it("copies the target's current filename if it was renamed while the menu was open", function()
    vim.api.nvim_buf_set_name(file, vim.fn.tempname() .. "/old.c")
    local pending = queued_action("5")
    vim.api.nvim_buf_set_name(file, vim.fn.tempname() .. "/new.c")
    local setreg, copied = vim.fn.setreg, nil
    vim.fn.setreg = function(reg, value)
      copied = { reg, value }
      return 0
    end
    local ok, err = pcall(pending)
    vim.fn.setreg = setreg
    assert.is_true(ok, tostring(err))
    assert.same({ "+", "new.c" }, copied)
  end)

  it("explains a copy request for an unnamed buffer", function()
    local pending = queued_action("3")
    local notify, message = vim.notify, nil
    vim.notify = function(text)
      message = text
    end
    local ok, err = pcall(pending)
    vim.notify = notify
    assert.is_true(ok, tostring(err))
    assert.matches("no filename", message or "")
  end)

  it("handles a buffer disappearing before a selected action runs", function()
    local pending = queued_action()
    vim.api.nvim_buf_delete(file, { force = true })
    local count = #vim.api.nvim_tabpage_list_wins(0)
    local ok, err = pcall(pending)
    assert.is_true(ok, tostring(err))
    assert.equals(count, #vim.api.nvim_tabpage_list_wins(0))
  end)

  it("cancels a queued action when the target leaves the buffer list", function()
    local pending = queued_action()
    vim.bo[file].buflisted = false
    local count = #vim.api.nvim_tabpage_list_wins(0)
    pending()
    assert.equals(count, #vim.api.nvim_tabpage_list_wins(0))
  end)

  it("does not execute a queued split in a different tab", function()
    local pending = queued_action()
    vim.cmd("tabnew")
    local original_buf = vim.api.nvim_get_current_buf()
    local ok, err = pcall(pending)
    local count, target = #vim.api.nvim_tabpage_list_wins(0), vim.api.nvim_get_current_buf()
    vim.cmd("tabclose!")
    assert.is_true(ok, tostring(err))
    assert.equals(1, count)
    assert.equals(original_buf, target)
  end)
end)
