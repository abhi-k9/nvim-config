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

  local function generate(line)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { line })
    vim.api.nvim_win_set_cursor(0, { 1, 6 })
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
end)
