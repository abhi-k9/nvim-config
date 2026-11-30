describe("context comment lookup across Lazy reloads", function()
  it("checks the cursor parser once for an unrelated filetype", function()
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buf)
    vim.bo[buf].filetype = "lua"
    local function lookup()
      local original, count = vim.treesitter.get_parser, 0
      vim.treesitter.get_parser = function(...)
        count = count + 1
        return original(...)
      end
      local ok, value = pcall(vim.filetype.get_option, "sh", "commentstring")
      vim.treesitter.get_parser = original
      assert.is_true(ok, tostring(value))
      return { value, count }
    end
    vim.filetype.get_option("sh", "commentstring")
    local expected = lookup()
    for _ = 1, 5 do
      vim.cmd("Lazy reload nvim-ts-context-commentstring")
    end
    local observed = lookup()
    vim.api.nvim_buf_delete(buf, { force = true })
    assert.same({ "# %s", 1 }, expected)
    assert.same(expected, observed)
  end)
end)
