describe("nested session scope restore", function()
  it("lets a newer restore own the listed buffers after a BufDelete hook", function()
    local core = require("scope.core")
    local policy = require("config.session")
    local tab = vim.api.nvim_get_current_tabpage()
    local bufs, names = {}, {}
    local hook, observe
    local nested_done, stale_unlists = false, 0
    local ok, err = xpcall(function()
      for i = 1, 3 do
        bufs[i] = vim.api.nvim_create_buf(true, false)
        names[i] = vim.fn.tempname()
        vim.api.nvim_buf_set_name(bufs[i], names[i])
      end
      vim.g.ScopeState = vim.json.encode({ cache = { { names[1] } } })
      observe = vim.api.nvim_create_autocmd("BufDelete", {
        buffer = bufs[3],
        callback = function()
          if nested_done then stale_unlists = stale_unlists + 1 end
        end,
      })
      hook = vim.api.nvim_create_autocmd("BufDelete", {
        buffer = bufs[2],
        once = true,
        callback = function()
          vim.g.ScopeState = vim.json.encode({ cache = { { names[3] } } })
          assert.is_true(policy.restore_scopes())
          nested_done = true
        end,
      })
      local result = policy.restore_scopes()
      assert.same({ bufs[3] }, core.cache[tab])
      assert.is_false(vim.bo[bufs[1]].buflisted)
      assert.is_true(vim.bo[bufs[3]].buflisted)
      assert.equals(0, stale_unlists)
      assert.is_false(result)
    end, debug.traceback)
    if observe then pcall(vim.api.nvim_del_autocmd, observe) end
    if hook then pcall(vim.api.nvim_del_autocmd, hook) end
    vim.g.ScopeState = nil
    for _, b in ipairs(bufs) do
      vim.api.nvim_buf_delete(b, { force = true })
    end
    assert.is_true(ok, tostring(err))
  end)
end)
