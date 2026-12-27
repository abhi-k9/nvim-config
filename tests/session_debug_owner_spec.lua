describe("session save debugger layout ownership", function()
  local dap, ui, session, current, hooks

  before_each(function()
    require("lazy.core.loader").load("nvim-dap-ui", { cmd = "spec" })
    dap, ui = require("dap"), require("dapui")
    session = dap.session
    ui.open()
    current = {}
    dap.session = function()
      return current
    end
    hooks = require("config.session_panels")()
  end)

  after_each(function()
    dap.session = session
    ui.close()
  end)

  local function hidden()
    assert.equals(-1, vim.fn.bufwinid(ui.elements.scopes.buffer()))
    assert.equals(-1, vim.fn.bufwinid(ui.elements.repl.buffer()))
  end

  it("leaves a replacement debug session's panels alone", function()
    hooks.close()
    current = {}
    hooks.complete({ success = true })
    hidden()
  end)

  it("leaves replacement layouts alone when DAP UI is reconfigured during a save", function()
    hooks.close()
    ui.setup()
    hooks.complete({ success = false })
    hidden()
  end)

  it("keeps post-mortem panels out of a newly started session", function()
    current = nil
    hooks.close()
    current = {}
    hooks.complete({ success = true })
    hidden()
  end)

  it("does not reopen layouts if debugging ends during save", function()
    hooks.close()
    current = nil
    hooks.complete({ success = true })
    hidden()
  end)

  it("stops restoring when reopening the first panel switches sessions", function()
    current = nil
    hooks.close()
    vim.api.nvim_create_autocmd("WinNew", {
      once = true,
      callback = function()
        current = {}
      end,
    })
    hooks.complete({ success = true })
    assert.is_true(vim.fn.bufwinid(ui.elements.repl.buffer()) > 0)
    assert.equals(-1, vim.fn.bufwinid(ui.elements.scopes.buffer()))
  end)
end)
