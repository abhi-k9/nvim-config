describe("ConfigHelp guide links", function()
  local origin
  before_each(function()
    origin = vim.api.nvim_get_current_win()
    vim.cmd.ConfigHelp("quickstart")
  end)
  after_each(function()
    if vim.api.nvim_get_current_win() ~= origin then vim.api.nvim_win_close(0, true) end
  end)

  it("follows the crash recovery link and returns directly to the source editor", function()
    local source = vim.api.nvim_get_current_buf()
    assert.is_true(vim.fn.search("swap-files.md") > 0)
    vim.api.nvim_feedkeys("gf", "mx", false)
    assert.equals("## Recover unsaved work", vim.api.nvim_get_current_line())
    assert.is_false(vim.api.nvim_buf_is_valid(source))
    assert.is_false(vim.bo.modifiable)
    vim.api.nvim_feedkeys("q", "mx", false)
    assert.equals(origin, vim.api.nvim_get_current_win())
  end)

  it("resolves labels and same-page links without opening arbitrary files", function()
    assert.is_true(vim.fn.search("Context help") > 0)
    vim.api.nvim_feedkeys("gf", "mx", false)
    assert.equals("# Find help inside a workflow", vim.api.nvim_get_current_line())
    for _, target in ipairs({
      "../../README.md",
      "https://example.org/file.md",
      "../workflows/swap-files.md#missing",
      "#find-help-inside-a-workflow",
    }) do
      local source = vim.api.nvim_get_current_buf()
      vim.bo.modifiable = true
      vim.api.nvim_buf_set_lines(0, 0, 1, false, { "[test](" .. target .. ")" })
      vim.bo.modifiable = false
      vim.api.nvim_feedkeys("gf", "mx", false)
      if target:sub(1, 1) == "#" then
        assert.equals("# Find help inside a workflow", vim.api.nvim_get_current_line())
      else
        assert.equals(source, vim.api.nvim_get_current_buf())
      end
    end
  end)
end)
