describe("session save debugger layout ownership", function()
  local dap, ui, windows, current, opened, opts

  before_each(function()
    dap, ui, windows = package.loaded.dap, package.loaded.dapui, package.loaded["dapui.windows"]
    current, opened = {}, {}
    package.loaded.dap = {
      session = function()
        return current
      end,
    }
    package.loaded.dapui = {
      close = function() end,
      open = function(layout)
        table.insert(opened, layout.layout)
      end,
    }
    local layout = {
      is_open = function()
        return true
      end,
    }
    package.loaded["dapui.windows"] = { layouts = { layout, layout } }
    opts = dofile(vim.fn.getcwd() .. "/lua/plugins/session.lua").opts
  end)

  after_each(function()
    package.loaded.dap, package.loaded.dapui, package.loaded["dapui.windows"] = dap, ui, windows
  end)

  it("leaves a replacement debug session's panels alone", function()
    opts.pre_save_cmds[2]()
    current = {}
    opts.save_complete_cmds[1]({ success = true })
    assert.same({}, opened)
  end)

  it("leaves replacement layouts alone when DAP UI is reconfigured during a save", function()
    opts.pre_save_cmds[2]()
    -- A compact layout rebuild replaces the layout list on the same debug session.
    local state = package.loaded["dapui.windows"]
    state.layouts = { state.layouts[2] }
    opts.save_complete_cmds[1]({ success = false })
    assert.same({}, opened)
  end)

  it("keeps post-mortem panels out of a newly started session", function()
    current = nil
    opts.pre_save_cmds[2]()
    current = {}
    opts.save_complete_cmds[1]({ success = true })
    assert.same({}, opened)
  end)

  it("stops restoring when reopening the first panel switches sessions", function()
    opts.pre_save_cmds[2]()
    package.loaded.dapui.open = function(layout)
      table.insert(opened, layout.layout)
      current = {}
    end
    opts.save_complete_cmds[1]({ success = true })
    assert.same({ 2 }, opened)
  end)
end)
