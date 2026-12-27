local api = vim.api

describe("static indent guides", function()
  local path, buf, win, guides, ns, set_mark

  local function marks()
    guides.draw(win, buf)
    return api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
  end

  before_each(function()
    set_mark = api.nvim_buf_set_extmark
    path = vim.fn.tempname() .. ".cpp"
    vim.fn.writefile({ "int f() {", "  if (ok) {", "    return 1;", "  }", "}" }, path)
    vim.cmd.tabedit(path)
    buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
    guides = require("blink.indent")
    ns = require("blink.indent.config").static.ns
    vim.bo.shiftwidth = 2
    vim.cmd("redraw!")
    guides.draw(win, buf, true)
    assert.equals(3, #marks())
  end)

  after_each(function()
    api.nvim_buf_set_extmark = set_mark
    vim.cmd("tabclose!")
    api.nvim_buf_delete(buf, { force = true })
    vim.fn.delete(path)
  end)

  it("leaves static extmarks in place during ordinary typing", function()
    local before, writes = marks(), 0
    -- Clearing a namespace can reuse the same IDs on the next draw.
    api.nvim_buf_set_extmark = function(b, namespace, ...)
      if b == buf and namespace == ns then writes = writes + 1 end
      return set_mark(b, namespace, ...)
    end
    for _, char in ipairs({ "a", "b", "π" }) do
      api.nvim_buf_set_text(buf, 2, 7, 2, 7, { char })
      assert.same(before, marks())
    end
    assert.equals(0, writes)
  end)

  it("repairs shifted and missing anchors even with identical indentation", function()
    api.nvim_buf_set_lines(buf, 2, 3, false, { "    return 2;" })
    local current = marks()
    assert.equals(3, #current)
    assert.same({ 2, 0 }, { current[2][2], current[2][3] })
    api.nvim_buf_del_extmark(buf, ns, current[1][1])
    api.nvim_buf_set_text(buf, 2, 7, 2, 7, { "x" })
    assert.equals(3, #marks())
  end)

  it("redraws changed whitespace and honors local display settings", function()
    api.nvim_buf_set_text(buf, 2, 0, 2, 2, { "" })
    assert.equals("│ ", marks()[2][4].virt_text[1][1])
    vim.wo.list = true
    vim.wo.listchars = "space:."
    guides.draw(win, buf, true)
    assert.equals("│.", marks()[2][4].virt_text[1][1])
    api.nvim_buf_set_text(buf, 2, 0, 2, 2, { "" })
    assert.equals(2, #marks())
  end)

  it("honors a forced redraw after an in-place change to the static style", function()
    local style = require("blink.indent.config").static
    local before = style.char
    style.char = "|"
    local ok, err = pcall(guides.draw, win, buf, true)
    style.char = before
    assert(ok, err)
    local drawn = api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
    assert.equals("| ", drawn[1][4].virt_text[1][1])
  end)

  it("keeps different whitespace at the same indentation level distinct", function()
    vim.bo.tabstop = 2
    vim.wo.listchars = "tab:>-,space:."
    api.nvim_buf_set_text(buf, 2, 0, 2, 4, { "  \t" })
    assert.equals("│.│-", marks()[2][4].virt_text[1][1])
    api.nvim_buf_set_text(buf, 2, 2, 2, 3, { "  " })
    assert.equals("│.│.", marks()[2][4].virt_text[1][1])
  end)

  it("leaves setup to Blink when the renderer has no reusable cache", function()
    local original = package.loaded["blink.indent.static"]
    local renderer = { draw = error }
    package.loaded["blink.indent.static"] = renderer
    local setup, configured = guides.setup
    guides.setup = function(opts)
      configured = opts
    end
    local ok, err = pcall(function()
      dofile("lua/config/indent_guides.lua").setup({ static = { char = "|" } })
    end)
    guides.setup, package.loaded["blink.indent.static"] = setup, original
    assert(ok, err)
    assert.equals("|", configured.static.char)
    assert.equals(error, renderer.draw)
  end)

  it("restores guides after a buffer-local toggle", function()
    guides.enable(false, { bufnr = buf })
    assert.same({}, marks())
    guides.enable(true, { bufnr = buf })
    assert.equals(3, #marks())
  end)

  it("still reconciles closed and reopened fold headers", function()
    vim.wo.foldmethod = "manual"
    vim.cmd("2,4fold")
    assert.equals(2, vim.fn.foldclosed(2))
    api.nvim_buf_set_text(buf, 0, 4, 0, 4, { "x" })
    assert.equals(2, #marks())
    vim.cmd("normal! zR")
    api.nvim_buf_set_text(buf, 0, 4, 0, 4, { "y" })
    assert.equals(3, #marks())
  end)

  -- Both the static overlays and the scope use the same guide character.
  local function split_marks(window, priority)
    local result = {}
    for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
      local opts = mark[4]
      if opts.virt_text and opts.virt_text[1][1]:find("│") and opts.priority == priority then
        local wins = api.nvim__ns_get(opts.ns_id).wins
        if vim.deep_equal(wins, { window }) then table.insert(result, mark) end
      end
    end
    return result
  end

  it("renders each viewport once and keeps independent scopes after edits", function()
    local lines = {}
    for _ = 1, 40 do
      vim.list_extend(lines, { "int f() {", "  return 1;", "}" })
    end
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.cmd.vsplit()
    local other = api.nvim_get_current_win()
    api.nvim_win_set_cursor(win, { 14, 2 })
    api.nvim_win_set_cursor(other, { 104, 2 })
    vim.cmd("redraw!")
    local function draw_both()
      guides.draw(win, buf)
      guides.draw(other, buf)
    end
    draw_both()
    local style = require("blink.indent.config")
    local left, right =
      split_marks(win, style.static.priority), split_marks(other, style.static.priority)
    assert.is_true(#left > 0 and #right > 0)
    assert.is_true(left[#left][2] < right[1][2])
    assert.equals(13, split_marks(win, style.scope.priority)[1][2])
    assert.equals(103, split_marks(other, style.scope.priority)[1][2])

    local writes = 0
    api.nvim_buf_set_extmark = function(b, namespace, ...)
      if b == buf then writes = writes + 1 end
      return set_mark(b, namespace, ...)
    end
    draw_both()
    draw_both()
    assert.equals(0, writes)
    api.nvim_buf_set_extmark = set_mark
    -- The first draw consumes the plugin's buffer-wide changedtick.
    -- The second window must still see the new indentation.
    api.nvim_buf_set_text(buf, 103, 0, 103, 2, { "" })
    draw_both()
    assert.same(left, split_marks(win, style.static.priority))
    assert.equals(#right - 1, #split_marks(other, style.static.priority))
  end)

  it("applies a forced style change to both views", function()
    vim.cmd.vsplit()
    local other = api.nvim_get_current_win()
    guides.draw_all(true)
    local style = require("blink.indent.config").static
    local before = style.priority
    style.priority = before + 1
    local ok, err = pcall(guides.draw_all, true)
    style.priority = before
    assert(ok, err)
    for _, window in ipairs({ win, other }) do
      assert.equals(3, #split_marks(window, before + 1))
      assert.same({}, split_marks(window, before))
    end
  end)

  it("clears both views on toggle and reuses namespace IDs after a split closes", function()
    local function split()
      vim.cmd.vsplit()
      local other = api.nvim_get_current_win()
      vim.cmd("redraw!")
      guides.draw_all(true)
      local priority = require("blink.indent.config").static.priority
      local ids =
        { split_marks(win, priority)[1][4].ns_id, split_marks(other, priority)[1][4].ns_id }
      table.sort(ids)
      return other, ids
    end
    local other, ids = split()
    guides.enable(false, { bufnr = buf })
    for _, id in ipairs(ids) do
      assert.same({}, api.nvim_buf_get_extmarks(buf, id, 0, -1, {}))
    end
    guides.enable(true, { bufnr = buf })
    api.nvim_win_close(other, true)
    assert.equals(3, #marks())
    for _, id in ipairs(ids) do
      assert.same({}, api.nvim_buf_get_extmarks(buf, id, 0, -1, {}))
    end
    local _, again = split()
    assert.same(ids, again)
  end)

  it("discards the old view when a split switches buffers", function()
    vim.cmd.vsplit()
    local other = api.nvim_get_current_win()
    guides.draw_all(true)
    local priority = require("blink.indent.config").static.priority
    local old = split_marks(other, priority)[1][4].ns_id
    vim.cmd.enew()
    guides.draw(other, api.nvim_get_current_buf())
    assert.same({}, api.nvim_buf_get_extmarks(buf, old, 0, -1, {}))
    assert.equals(3, #marks())
  end)

  it("restores the renderer after a failed split draw", function()
    vim.cmd.vsplit()
    local config = require("blink.indent.config")
    local scope = require("blink.indent.scope")
    local original, scope_ns = scope.draw, config.scope.ns
    scope.draw = function()
      error("test draw failure")
    end
    local ok, err = pcall(guides.draw, win, buf, true)
    scope.draw = original
    assert.is_false(ok)
    assert.matches("test draw failure", err)
    assert.equals(ns, config.static.ns)
    assert.equals(scope_ns, config.scope.ns)
    guides.draw(win, buf)
    assert.equals(3, #split_marks(win, config.static.priority))
  end)
end)
