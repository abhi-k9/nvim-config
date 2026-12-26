describe("standalone fold providers", function()
  local api = vim.api
  local original, buf, path

  after_each(function()
    api.nvim_set_current_buf(original)
    if buf and api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    vim.fn.delete(path)
  end)

  it(
    "falls back to Tree-sitter and finds new folds after an edit without external promises",
    function()
      original = api.nvim_get_current_buf()
      path = vim.fn.tempname() .. ".lua"
      -- Flat indentation makes the syntax provider distinguishable from indent.
      vim.fn.writefile({ "local function one()", "return 1", "end", "" }, path)
      api.nvim_cmd({ cmd = "edit", args = { path } }, {})
      buf = api.nvim_get_current_buf()
      assert.is_true(vim.wait(3000, function()
        return vim.fn.foldlevel(1) == 1
      end))

      api.nvim_buf_set_lines(buf, -1, -1, false, { "local function two()", "return 2", "end" })
      vim.cmd("silent write")
      assert.is_true(vim.wait(3000, function()
        return vim.fn.foldlevel(5) == 1
      end))
      api.nvim_win_set_cursor(0, { 1, 0 })
      api.nvim_feedkeys("zM", "mx", false)
      assert.equals(3, vim.fn.foldclosedend(1))
      vim.cmd("normal! zj")
      assert.equals(5, api.nvim_win_get_cursor(0)[1])
      assert.equals(7, vim.fn.foldclosedend(5))
      -- A leftover checkout in an upgrade profile must not mask a dependency.
      assert.is_nil(package.loaded.promise)
      assert.is_nil(package.loaded.async)
    end
  )

  it("keeps manual previews on a large file and resumes folding after a small reread", function()
    original = api.nvim_get_current_buf()
    path = vim.fn.tempname() .. ".py"
    local rows = 300000
    vim.fn.writefile(vim.fn["repeat"]({ "# 01234567" }, rows), path)
    api.nvim_cmd({ cmd = "edit", args = { path } }, {})
    buf = api.nvim_get_current_buf()
    local ufo = require("ufo")
    assert.is_true(vim.b[buf].big_file)
    assert.is_true(ufo.hasAttached(0))
    assert.equals("manual", vim.wo.foldmethod)
    vim.cmd(("%d,%dfold"):format(rows - 3, rows - 1))
    vim.cmd("redraw!")
    assert.equals(rows - 1, vim.fn.foldclosedend(rows - 3))
    assert.is_truthy(vim.fn.foldtextresult(rows - 3):find("01234567", 1, true))
    api.nvim_win_set_cursor(0, { rows - 3, 0 })
    local preview = assert(ufo.peekFoldedLinesUnderCursor())
    assert.equals(4, api.nvim_buf_line_count(api.nvim_win_get_buf(preview)))
    ufo.detach(0)
    assert.is_false(api.nvim_win_is_valid(preview))
    assert.is_falsy(ufo.hasAttached(buf))
    ufo.attach(0)
    assert.is_true(ufo.hasAttached(buf))

    vim.fn.writefile({ "def small():", "    return 1", "after = 2" }, path)
    vim.cmd("edit!")
    assert.is_nil(vim.b[buf].big_file)
    assert.is_true(vim.wait(3000, function()
      return vim.fn.foldlevel(1) == 1
    end))
    assert.is_nil(package.loaded.promise)
    assert.is_nil(package.loaded.async)
  end)
end)

describe("fold headers", function()
  it("measures tabs from their actual column and fits narrow splits", function()
    require("lazy").load({ plugins = { "nvim-ufo" } })
    local render = dofile("lua/plugins/folding.lua").opts.fold_virt_text_handler
    local truncate = require("ufo.utils").truncateStrByWidth
    local suffix = " " .. require("config.icons").misc.fold .. " 12 "
    local text = { { "abc", "Comment" }, { "\tX", "String" }, { "界", "Number" } }
    local function header(width)
      local parts = {}
      for _, chunk in ipairs(render(text, 1, 13, width, truncate)) do
        table.insert(parts, chunk[1])
      end
      return table.concat(parts)
    end
    local prefix = "abc\tX"
    local width = vim.fn.strdisplaywidth(prefix .. suffix)
    assert.equals(prefix .. suffix, header(width))
    assert.equals(prefix .. suffix .. " ", header(width + 1))
    for columns = 0, width + 2 do
      assert.is_true(vim.fn.strdisplaywidth(header(columns)) <= columns, "width " .. columns)
    end
  end)
end)
