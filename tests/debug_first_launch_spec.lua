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
    local select = vim.ui.select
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

      -- A companion failure happens after the script was published. No
      -- manual save may send a disconnect or terminate to the adapter.
      local owner = assert(dap.session())
      config.root_dir = root .. "/sessions/"
      config.save_extra_data = function()
        error("injected extra-data failure")
      end
      assert.is_false(require("auto-session").save_session("Debug"))
      assert.equals(1, vim.fn.filereadable(config.root_dir .. "Debug.vim"))
      assert.equals(owner, dap.session())
      assert.is_true(require("dapui.windows").visible("scopes"))
      for _, request in ipairs(server.spy.requests) do
        assert.is_false(request.command == "terminate" or request.command == "disconnect")
      end
    end, debug.traceback)
    config.root_dir, vim.v.this_session, config.save_extra_data = old_root, previous, extra
    vim.ui.select = select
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
