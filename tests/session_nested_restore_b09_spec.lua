describe("nested session scope restore", function()
  it("lets a newer restore own the listed buffers after a BufDelete hook", function()
    local scope = require("scope")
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
        buf = bufs[3],
        callback = function()
          if nested_done then stale_unlists = stale_unlists + 1 end
        end,
      })
      hook = vim.api.nvim_create_autocmd("BufDelete", {
        buf = bufs[2],
        once = true,
        callback = function()
          vim.g.ScopeState = vim.json.encode({ cache = { { names[3] } } })
          assert.is_true(policy.restore_scopes())
          nested_done = true
        end,
      })
      local result = policy.restore_scopes()
      assert.same({ bufs[3] }, scope.buffers(tab))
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

describe("session visibility reconciliation", function()
  it("leaves the newer cache alone after a rescued buffer triggers a restore", function()
    local scope = require("scope")
    local tab = vim.api.nvim_get_current_tabpage()
    local buffers, hook = {}, nil
    local ok, err = xpcall(function()
      for i = 1, 2 do
        buffers[i] = vim.api.nvim_create_buf(false, false)
        vim.api.nvim_buf_set_name(buffers[i], vim.fn.tempname())
      end
      local name = vim.api.nvim_buf_get_name(buffers[1])
      hook = vim.api.nvim_create_autocmd("BufAdd", {
        buf = buffers[1],
        once = true,
        callback = function()
          vim.g.ScopeState = vim.json.encode({ cache = { { name } } })
          assert.is_true(require("config.session").restore_scopes())
        end,
      })
      assert.is_false(require("config.session").reconcile_scopes())
      assert.same({ buffers[1] }, scope.buffers(tab))
      assert.is_false(vim.bo[buffers[2]].buflisted)
    end, debug.traceback)
    if hook then pcall(vim.api.nvim_del_autocmd, hook) end
    for _, buf in ipairs(buffers) do
      vim.api.nvim_buf_delete(buf, { force = true })
    end
    vim.g.ScopeState = nil
    assert.is_true(ok, tostring(err))
  end)
end)
