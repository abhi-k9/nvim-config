describe("parser setup ownership", function()
  local ts, install, ready, enabled, spec
  local submissions, complete, notify

  before_each(function()
    ts = require("nvim-treesitter")
    install, ready = ts.install, require("config.tooling").parsers_ready
    enabled = vim.g.treesitter_auto_install
    vim.g.treesitter_auto_install = true
    require("config.tooling").parsers_ready = function()
      return true
    end
    submissions, complete, notify = {}, nil, vim.notify
    ts.install = function(langs)
      table.insert(submissions, vim.deepcopy(langs))
      return {
        await = function(_, cb)
          complete = cb
        end,
      }
    end
    spec = dofile("lua/plugins/treesitter.lua")[1]
  end)

  after_each(function()
    ts.install, require("config.tooling").parsers_ready = install, ready
    vim.g.treesitter_auto_install = enabled
    vim.notify = notify
  end)

  it("submits only the latest selection when setup is reloaded before startup", function()
    spec.config(nil, { parsers = { "cpp" } })
    spec.config(nil, { parsers = {} })
    spec.config(nil, { parsers = { "lua" } })
    assert.is_true(vim.wait(1000, function()
      return vim.deep_equal(submissions[#submissions], { "lua" })
    end))
    assert.same({ { "lua" } }, submissions)
    assert.equals(1, #vim.api.nvim_get_autocmds({ group = "user_treesitter", event = "FileType" }))
  end)

  it("retires queued session and install callbacks after setup is replaced", function()
    spec.config(nil, { parsers = { "lua" } })
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_call(buf, function()
      vim.cmd("noautocmd setfiletype lua")
    end)
    vim.api.nvim_exec_autocmds("FileType", { buffer = buf, group = "user_treesitter" })
    assert.is_true(vim.wait(1000, function()
      return complete ~= nil
    end))
    vim.api.nvim_exec_autocmds("SessionLoadPost", { group = "user_treesitter_session" })
    complete(nil, true)
    spec.config(nil, { parsers = {} })
    vim.treesitter.stop(buf)
    vim.wait(30, function()
      return vim.treesitter.highlighter.active[buf] ~= nil
    end)
    local attached = vim.treesitter.highlighter.active[buf] ~= nil
    vim.api.nvim_buf_delete(buf, { force = true })
    assert.is_false(attached)
  end)

  it("ignores a retired on-demand failure after the buffer is deleted", function()
    spec.config(nil, { parsers = { "lua" } })
    assert.is_true(vim.wait(1000, function()
      return complete ~= nil
    end))
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_call(buf, function()
      vim.cmd("noautocmd setfiletype zig")
    end)
    -- Use an available grammar name, independently of the machine's parser cache.
    local add = vim.treesitter.language.add
    vim.treesitter.language.add = function(lang, ...)
      if lang == "zig" then return nil end
      return add(lang, ...)
    end
    local ok, err = pcall(vim.api.nvim_exec_autocmds, "FileType", {
      buffer = buf,
      group = "user_treesitter",
    })
    vim.treesitter.language.add = add
    assert.is_true(ok, tostring(err))
    assert.same({ "zig" }, submissions[#submissions])
    vim.api.nvim_buf_delete(buf, { force = true })
    spec.config(nil, { parsers = {} })
    local warned = false
    vim.notify = function(message, ...)
      if message:find("zig parser install failed", 1, true) then warned = true end
      return notify(message, ...)
    end
    complete("old failure", false)
    local drained = false
    vim.schedule(function()
      drained = true
    end)
    assert.is_true(vim.wait(1000, function()
      return drained
    end))
    assert.is_false(warned)
  end)
end)
