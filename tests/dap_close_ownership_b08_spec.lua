describe("DAP callbacks after shared panels close", function()
  local original_dap, original_ui, preference
  local before, sessions, opened, closed
  before_each(function()
    original_dap, original_ui = package.loaded.dap, package.loaded.dapui
    preference = vim.g.dap_autoclose_ui
    vim.g.dap_autoclose_ui = true
    before = { launch = {}, attach = {}, event_exited = {}, event_terminated = {} }
    sessions, opened, closed = {}, 0, 0
    package.loaded.dap = {
      listeners = { before = before },
      sessions = function()
        return sessions
      end,
    }
    package.loaded.dapui = {
      setup = function() end,
      open = function()
        opened = opened + 1
      end,
      close = function()
        closed = closed + 1
      end,
    }
    dofile("lua/plugins/dap.lua")[3].config(nil, {})
  end)

  after_each(function()
    package.loaded.dap, package.loaded.dapui = original_dap, original_ui
    vim.g.dap_autoclose_ui = preference
  end)

  it("leaves reopened panels alone when an older transport close drains last", function()
    local old, last = { on_close = {} }, { on_close = {} }
    sessions = { old, last }
    before.launch.dapui_config(old)
    before.attach.dapui_config(last)
    before.event_exited.dapui_config(old)
    assert.equals(0, closed)
    old.closed, sessions = true, { last }
    old.on_close.dapui_config()
    before.event_terminated.dapui_config(last)
    last.closed, sessions = true, {}
    assert.equals(1, closed)
    package.loaded.dapui.open()
    local drained = false
    vim.schedule(function()
      drained = true
    end)
    assert.is_true(vim.wait(1000, function()
      return drained
    end))
    assert.equals(1, closed)
  end)

  it("ignores a successful launch response received after exit closed the panels", function()
    local session = { on_close = {} }
    sessions = { session }
    before.event_exited.dapui_config(session)
    before.launch.dapui_config(session)
    before.event_terminated.dapui_config(session)
    assert.equals(1, closed)
    assert.equals(0, opened)
  end)
end)
