-- A prompt callback can move the cursor even while a session owns the signs.
-- A cancelled mapping should leave both the breakpoint and panel choices alone.
local function check_prompt(source)
  local buf = vim.fn.bufnr(source)
  local win = vim.fn.bufwinid(buf)
  assert.is_true(win > 0)
  vim.api.nvim_win_call(win, function()
    vim.api.nvim_win_set_cursor(win, { 2, 0 })
    vim.schedule(function()
      vim.api.nvim_win_set_cursor(win, { 3, 0 })
      vim.api.nvim_feedkeys(vim.keycode("ignored<CR>"), "t", false)
    end)
    vim.api.nvim_feedkeys(vim.g.mapleader .. "dP", "xt", false)
    assert.equals(3, vim.api.nvim_win_get_cursor(win)[1])
    local signs = require("dap.breakpoints").get(buf)[buf]
    assert.equals(1, #signs)
    assert.equals(2, signs[1].line)
    assert.is_nil(signs[1].logMessage)
    vim.api.nvim_win_set_cursor(win, { 2, 0 })
  end)
end

-- Recycle both handles so a cached value from the first stop cannot satisfy
-- the check after F10. The fixture only answers requests from nvim-dap.
local function check_registers(client, source)
  local ui, windows = require("dapui"), require("dapui.windows")
  local stop, reads = 1, 0
  function client:threads(req)
    self:send_response(req, { threads = { { id = 1, name = "main" } } })
  end
  function client:stackTrace(req)
    local frame = { id = 7, name = "main", line = 2, column = 1, source = { path = source } }
    self:send_response(req, { stackFrames = { frame }, totalFrames = 1 })
  end
  function client:scopes(req)
    local scope = { name = "Registers", expensive = true, variablesReference = 42 }
    self:send_response(req, { scopes = { scope } })
  end
  function client:variables(req)
    reads = reads + 1
    local reg = { name = "r0", value = tostring(stop), variablesReference = 0 }
    self:send_response(req, { variables = { reg } })
  end
  function client:next(req)
    self:send_response(req, {})
    self:send_event("continued", { threadId = 1, allThreadsContinued = true })
    stop = stop + 1
    self:send_event("stopped", { reason = "step", threadId = 1 })
  end
  local buf = ui.elements.scopes.buffer()
  local function expect(text)
    assert.is_true(
      vim.wait(5000, function()
        local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
        return table.concat(lines, "\n"):find(text, 1, true) ~= nil
      end),
      "missing " .. text
    )
  end

  client:send_event("stopped", { reason = "breakpoint", threadId = 1 })
  expect("Registers:")
  assert.equals(0, reads)
  vim.api.nvim_win_call(vim.fn.bufwinid(buf), function()
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    vim.api.nvim_feedkeys(vim.keycode("<CR>"), "xt", false)
  end)
  expect("r0 = 1")
  vim.api.nvim_feedkeys(vim.keycode("<F10>"), "xt", false)
  expect("r0 = 2")

  -- A manual save must honor a deliberately hidden sidebar while leaving
  -- the other layout and live debugger alone.
  ui.close({ layout = 1 })
  check_prompt(source)
  assert.is_true(require("auto-session").save_session("Paused"))
  assert.is_false(windows.visible("scopes"))
  assert.is_true(windows.visible("repl"))
  ui.open({ layout = 1 })
  expect("r0 = 2")
  assert.equals(2, reads)
end

describe("first debug session", function()
  it("restores a saved breakpoint before F5 and opens panels on the first launch", function()
    local root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    local cwd = vim.fn.getcwd()
    vim.api.nvim_set_current_dir(root)
    root = vim.fs.normalize(vim.uv.fs_realpath(root))
    local source = root .. "/sample.cpp"
    vim.fn.writefile({ "int main() {", "  return 0;", "}" }, source)
    local store = vim.fn.stdpath("data") .. "/nvim_checkpoints"
    vim.fn.mkdir(store, "p")
    local saved = store .. "/v1-" .. vim.fn.sha256(root) .. ".json"
    local saved_breakpoints =
      { version = 1, root = root, breakpoints = { [source] = { { line = 2 } } } }
    vim.fn.writefile({ vim.json.encode(saved_breakpoints) }, saved)
    local select, autoclose = vim.ui.select, vim.g.dap_autoclose_ui
    local server
    local config = require("auto-session.config")
    local old_root, previous, extra = config.root_dir, vim.v.this_session, config.save_extra_data
    local ok, err = xpcall(function()
      vim.cmd.edit({ args = { source } })
      local buf = vim.api.nvim_get_current_buf()
      vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
      local plugins = require("lazy.core.config").plugins
      assert.is_truthy(plugins["persistent-breakpoints.nvim"]._.loaded)
      assert.is_nil(plugins["nvim-dap-ui"]._.loaded)
      assert.is_nil(plugins["nvim-dap-virtual-text"]._.loaded)
      assert.equals(2, require("dap.breakpoints").get(buf)[buf][1].line)

      -- Drive the real DAP protocol using the locked plugin's test adapter.
      server = dofile(plugins["nvim-dap"].dir .. "/spec/server.lua").spawn()
      local sent_breakpoint
      server.client.setBreakpoints = function(client, req)
        sent_breakpoint = req.arguments.breakpoints[1].line
        client:send_response(req, { breakpoints = { { verified = true, line = sent_breakpoint } } })
      end
      local dap = require("dap")
      dap.adapters.fixture = server.adapter
      dap.configurations.cpp = { { name = "First F5", type = "fixture", request = "launch" } }
      vim.ui.select = function(items, _, choose)
        for i, item in ipairs(items) do
          if item.name == "First F5" then return choose(item, i) end
        end
        error("F5 did not offer the test launch")
      end
      vim.api.nvim_feedkeys(vim.keycode("<F5>"), "xt", false)
      assert.is_true(
        vim.wait(5000, function()
          for _, win in ipairs(vim.api.nvim_list_wins()) do
            if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "dapui_scopes" then
              return sent_breakpoint == 2
            end
          end
          return false
        end),
        "first launch should open the scopes panel and send the restored breakpoint"
      )
      assert.is_truthy(plugins["nvim-dap-virtual-text"]._.loaded)

      local owner = assert(dap.session())
      config.root_dir = root .. "/sessions/"
      check_registers(server.client, source)
      -- A closed pane and a pending redistribution must survive a failed save.
      local windows = require("dapui.windows")
      vim.api.nvim_win_close(windows.layouts[1].opened_wins[3], true)
      vim.cmd("topleft 12vsplit")
      vim.cmd.close()
      -- A companion failure happens after the script was published. No
      -- manual save may send a disconnect or terminate to the adapter.
      config.save_extra_data = function()
        error("injected extra-data failure")
      end
      assert.is_false(require("auto-session").save_session("Debug"))
      assert.equals(1, vim.fn.filereadable(config.root_dir .. "Debug.vim"))
      assert.equals(owner, dap.session())
      assert.is_false(windows.visible("stacks"))
      assert.equals(40, vim.api.nvim_win_get_width(windows.layouts[1].opened_wins[1]))
      assert.is_true(windows.visible("scopes"))
      assert.is_true(windows.visible("repl"))
      for _, request in ipairs(server.spy.requests) do
        assert.is_false(request.command == "terminate" or request.command == "disconnect")
      end
      -- Let the adapter finish. A post-mortem console can remain visible
      -- without keeping the frame alive or entering the editor session.
      vim.g.dap_autoclose_ui = false
      server.client:send_event("exited", { exitCode = 0 })
      server.client:send_event("terminated", {})
      assert.is_true(vim.wait(5000, function()
        return dap.session() == nil
      end))
      check_prompt(source)
      assert.is_true(windows.visible("repl"))
      config.save_extra_data = extra
      assert.is_true(require("auto-session").save_session("Finished"))
      assert.is_false(windows.visible("stacks"))
      assert.equals(40, vim.api.nvim_win_get_width(windows.layouts[1].opened_wins[1]))
      assert.is_true(windows.visible("repl"))
      require("dapui").close()
      assert.is_true(require("auto-session").restore_session("Paused"))
      assert.is_nil(dap.session())
      assert.is_false(windows.visible("scopes"))
      assert.is_false(windows.visible("repl"))
    end, debug.traceback)
    config.root_dir, vim.v.this_session, config.save_extra_data = old_root, previous, extra
    vim.ui.select, vim.g.dap_autoclose_ui = select, autoclose
    if server then
      local session = require("dap").session()
      if session and not session.closed then session:close() end
      server.stop()
    end
    vim.api.nvim_set_current_dir(cwd)
    vim.fn.delete(saved)
    vim.fn.delete(root, "rf")
    assert.is_true(ok, err)
  end)
end)
