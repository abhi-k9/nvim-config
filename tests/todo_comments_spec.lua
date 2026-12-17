-- Real ripgrep and real plugin commands. Keep project searches in this fixture.
describe("TODO search and navigation", function()
  local dir, buf, original, win
  local api = vim.api
  local function wait_for(fn)
    assert.is_true(vim.wait(5000, fn, 20))
  end

  before_each(function()
    original, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile(
      { "-- TODO: recorded at 10:20:30: UTC", "-- FIXME: second" },
      dir .. "/sample.lua"
    )
    vim.cmd.lcd({ args = { dir } })
    vim.cmd.edit("sample.lua")
    buf = api.nvim_get_current_buf()
    -- Tests start before VimEnter, when setup is scheduled.
    local ready = false
    vim.schedule(function()
      ready = true
    end)
    wait_for(function()
      return ready
    end)
  end)

  after_each(function()
    vim.cmd("silent! cclose")
    vim.fn.setqflist({}, "f")
    if api.nvim_win_is_valid(win) then
      api.nvim_set_current_win(win)
      vim.cmd("silent! lclose")
      vim.fn.setloclist(win, {}, "f")
      vim.cmd("silent! only!")
      vim.cmd.lcd({ args = { vim.fn.getcwd(-1, -1) } })
      api.nvim_set_current_buf(original)
    end
    if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    vim.fn.delete(dir, "rf")
  end)

  it("keeps both source locations when a message contains a timestamp", function()
    vim.cmd.TodoQuickFix()
    wait_for(function()
      return vim.bo.buftype == "quickfix"
    end)
    local items = vim.fn.getqflist()
    assert.equals(2, #items)
    for row, item in ipairs(items) do
      assert.same({ buf, row, 4 }, { item.bufnr, item.lnum, item.col })
    end
    assert.matches("10:20:30: UTC", items[1].text)
  end)

  it("keeps quickfix results without opening a split in a new tab", function()
    vim.cmd("TodoQuickFix keywords=FIXME")
    vim.cmd.tabnew()
    local other, layout = api.nvim_get_current_win(), api.nvim_list_wins()
    wait_for(function()
      return #vim.fn.getqflist() == 1
    end)
    local focus, windows = api.nvim_get_current_win(), api.nvim_list_wins()
    vim.cmd("tabclose!")
    assert.equals(other, focus)
    assert.same(layout, windows)
    local item = vim.fn.getqflist()[1]
    assert.same({ buf, 2, 4, "FIXME: second" }, { item.bufnr, item.lnum, item.col, item.text })
  end)

  it("leaves newer compiler lists and their history intact", function()
    -- Hold real matches until both competing writes are visible. Waiting
    -- only for a Compiler title could pass before either callback ran.
    local search = require("todo-comments.search")
    local run, pending = search.search, {}
    search.search = function(callback, opts)
      return run(function(items)
        pending[#pending + 1] = function()
          assert.equals(2, #items)
          callback(items)
        end
      end, opts)
    end
    local ok, err = pcall(vim.cmd, "TodoQuickFix\nTodoLocList open=false")
    search.search = run
    assert.is_true(ok, tostring(err))
    wait_for(function()
      return #pending == 2
    end)
    local compiler = { title = "Compiler", items = { { bufnr = buf, lnum = 1, text = "error" } } }
    vim.fn.setqflist({}, " ", compiler)
    vim.fn.setloclist(win, {}, " ", compiler)
    local function state()
      local fields = { id = 0, title = 0, items = 0, changedtick = 0 }
      return {
        vim.fn.getqflist(fields),
        vim.fn.getloclist(win, fields),
        vim.fn.getqflist({ nr = "$" }).nr,
        vim.fn.getloclist(win, { nr = "$" }).nr,
        api.nvim_list_wins(),
      }
    end
    local before = state()
    for _, finish in ipairs(pending) do
      finish()
    end
    assert.same(before, state())
    assert.equals(win, api.nvim_get_current_win())
  end)

  it("uses the invoking window and latest unnamed buffer snapshot for a location list", function()
    vim.cmd.enew()
    local scratch = api.nvim_get_current_buf()
    local line = "-- café TODO: first FIXME: last"
    api.nvim_buf_set_lines(scratch, 0, -1, false, { line })
    vim.cmd("vsplit")
    local other = api.nvim_get_current_win()
    api.nvim_set_current_win(win)
    vim.cmd("TodoLocList current_buffer_only=true keywords=TODO")
    vim.cmd("TodoLocList current_buffer_only=true keywords=FIXME")
    api.nvim_set_current_win(other)
    local layout = api.nvim_list_wins()
    wait_for(function()
      return #vim.fn.getloclist(win) == 1
    end)
    local item = vim.fn.getloclist(win)[1]
    local col = line:find("FIXME", 1, true)
    assert.same({ scratch, 1, col }, { item.bufnr, item.lnum, item.col })
    assert.equals(other, api.nvim_get_current_win())
    assert.same(layout, api.nvim_list_wins())
    assert.equals(0, #vim.fn.getloclist(other))
    assert.is_true(vim.bo[scratch].modified)
    assert.equals(line, api.nvim_buf_get_lines(scratch, 0, 1, false)[1])
    api.nvim_buf_delete(scratch, { force = true })
  end)

  for _, list in ipairs({
    { mode = "qflist", key = "xq", command = "TodoQuickFix" },
    { mode = "loclist", key = "xL", command = "TodoLocList" },
  }) do
    it("refreshes an existing Trouble " .. list.mode .. " when TODO results open", function()
      local old = { { bufnr = buf, lnum = 1, col = 1, text = "previous build" } }
      if list.mode == "qflist" then
        vim.fn.setqflist(old)
      else
        vim.fn.setloclist(win, old)
      end
      vim.cmd.normal(vim.g.mapleader .. list.key)
      local trouble = require("trouble")
      wait_for(function()
        return vim.bo.filetype == "trouble" and #trouble.get_items(list.mode) == 1
      end)
      local panel = api.nvim_get_current_buf()
      api.nvim_set_current_win(win)
      vim.cmd(list.command .. " current_buffer_only=true")
      wait_for(function()
        -- Navigation follows rendered rows, which update after the item list.
        local rows = api.nvim_buf_get_lines(panel, 0, -1, false)
        return vim.bo.buftype == "quickfix"
          and table.concat(rows):find("FIXME: second", 1, true) ~= nil
      end)
      api.nvim_set_current_win(win)
      vim.cmd.normal("]q")
      wait_for(function()
        return vim.fn.col(".") == 4
      end)
      assert.equals(win, api.nvim_get_current_win())
      assert.equals(buf, api.nvim_get_current_buf())
      assert.matches("FIXME: second", api.nvim_get_current_line())
      trouble.close(list.mode)
    end)
  end

  it("jumps to comments and skips a Lua string containing a keyword", function()
    api.nvim_buf_set_lines(
      buf,
      0,
      -1,
      false,
      { "-- TODO: first", 'local text = "FIXME: example"', "-- BUG: third" }
    )
    vim.treesitter.start(buf, "lua")
    assert.is_truthy(vim.treesitter.get_parser(buf):parse()[1])
    api.nvim_win_set_cursor(0, { 1, 0 })
    vim.cmd.normal("]t")
    assert.same({ 3, 3 }, api.nvim_win_get_cursor(0))
    vim.cmd.normal("[t")
    assert.same({ 1, 3 }, api.nvim_win_get_cursor(0))
  end)
end)
