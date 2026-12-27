describe("Neogen declaration selection", function()
  local buf, previous

  before_each(function()
    previous = vim.api.nvim_get_current_buf()
    buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_current_buf(buf)
    vim.bo[buf].filetype = "lua"
  end)

  after_each(function()
    vim.snippet.stop()
    vim.cmd.stopinsert()
    vim.api.nvim_set_current_buf(previous)
    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  local function generate(line, col)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { line })
    vim.api.nvim_win_set_cursor(0, { 1, col or 6 })
    vim.api.nvim_feedkeys(vim.g.mapleader .. "cd", "mx", false)
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert.equals(line, table.remove(lines))
    return table.concat(lines, "\n")
  end

  -- Neovim ships the Lua parser, so this also exercises the real mapping
  -- and native snippet engine on runners without extra installed parsers.
  it("documents parameters on an assigned function", function()
    assert.matches("%-%-%-@param name ", generate("local greet = function(name) end"))
  end)

  it("uses a type annotation for a plain local value", function()
    assert.matches("^%-%-%-@type ", generate("local count = 1"))
  end)

  it("offers Lua targets and keeps the configured native placeholder text", function()
    local neogen = require("neogen")
    local targets = vim.fn.getcompletion("Neogen ", "cmdline")
    table.sort(targets)
    assert.same({ "class", "file", "func", "type" }, targets)
    assert.equals("doxygen", neogen.get_template("c").annotation_convention)
    assert.equals("doxygen", neogen.get_template("cpp").annotation_convention)
    assert.equals("doxygen", neogen.get_template("cuda").annotation_convention)
    assert.equals("tsdoc", neogen.get_template("typescriptreact").annotation_convention)
    local doc = generate("local function greet(name) return name end")
    assert.equals(
      "--- [TODO:description]\n---@param name [TODO:parameter]\n---@return [TODO:return]",
      doc
    )
    assert.is_true(vim.snippet.active())
  end)

  it(
    "previews one return for a Lua method with multiple paths without editing the buffer",
    function()
      local lines = {
        "local M = {}",
        "function M:choose(x)",
        "  if x then return 1 else return 2 end",
        "end",
      }
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
      vim.api.nvim_win_set_cursor(0, { 2, 11 })
      local snippet, row = require("neogen").generate({ return_snippet = true })
      assert.equals(1, row)
      assert.same({
        "--- ${1:[TODO:description]}",
        "---@param x ${2:[TODO:parameter]}",
        "---@return ${3:[TODO:return]}",
      }, snippet)
      assert.same(lines, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
      assert.is_false(vim.snippet.active())
    end
  )

  it("selects only the second signature in a multiple assignment", function()
    local line = "local x,y = function(aa) return aa end, function(bb) return bb end"
    local result = generate(line, line:find("bb", 1, true) - 1)
    assert.equals(
      "--- [TODO:description]\n---@param bb [TODO:parameter]\n---@return [TODO:return]",
      result
    )
  end)

  it("leaves a shared assignment separator alone", function()
    assert.equals("", generate("local x,y = function(a) end, function(b) end", 7))
    assert.is_false(vim.snippet.active())
  end)

  it("excludes callback returns and bare exits from the outer annotation", function()
    local result = generate("local function run(x) visit(function(y) return y end) return end")
    assert.equals("--- [TODO:description]\n---@param x [TODO:parameter]", result)
  end)

  it("keeps an existing Lua annotation unchanged", function()
    local lines = { "--- Kept", "---@return number", "local function count() return 1 end" }
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.api.nvim_win_set_cursor(0, { 3, 6 })
    vim.api.nvim_feedkeys(vim.g.mapleader .. "cd", "mx", false)
    assert.same(lines, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    assert.is_false(vim.snippet.active())
  end)
end)
