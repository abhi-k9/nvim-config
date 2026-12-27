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
end)
