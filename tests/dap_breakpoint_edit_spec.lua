describe("DAP UI breakpoint edits", function()
  it("saves the replacement sign through the host's only breakpoint store", function()
    local api = vim.api
    local cwd, input = vim.fn.getcwd(), vim.ui.input
    local root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    root = vim.fs.normalize(vim.uv.fs_realpath(root))
    local file = root .. "/main.cpp"
    vim.fn.writefile({ "int main() {", "  return 0;", "}" }, file)
    local saved = vim.fn.stdpath("data")
      .. "/nvim_checkpoints/v1-"
      .. vim.fn.sha256(root)
      .. ".json"
    local function press(keys)
      api.nvim_feedkeys(vim.keycode(keys), "xt", false)
    end
    local ok, err = xpcall(function()
      vim.cmd.cd(root)
      vim.cmd.edit({ args = { file } })
      local buf = api.nvim_get_current_buf()
      api.nvim_win_set_cursor(0, { 2, 0 })
      press("<F9>")
      local dap = require("dap")
      dap.set_breakpoint("old")
      press(vim.g.mapleader .. "du")
      local ui = require("dapui")
      assert.is_false(require("dapui.config").persist_breakpoints)
      local pane = ui.elements.breakpoints
      local done
      vim.ui.input = function(_, callback)
        done = callback
      end
      local function edit()
        pane.render()
        local win = vim.fn.bufwinid(pane.buffer())
        assert.is_true(win > 0)
        done = nil
        api.nvim_win_call(win, function()
          api.nvim_win_set_cursor(win, { 3, 0 })
          press("e")
        end)
        assert.is_function(done)
        return done
      end

      -- The external store owns the tracked source. Completing the old
      -- pane prompt must not replace its new sign before BufWritePost.
      local stale = edit()
      dap.set_breakpoint("new", "4")
      stale("stale")
      local function check(condition)
        local live = require("dap.breakpoints").get(buf)[buf][1]
        assert.equals(condition, live.condition)
        assert.equals("4", live.hitCondition)
        vim.cmd.write()
        local disk = vim.json.decode(vim.fn.readfile(saved)[1])
        assert.same(
          { { line = 2, condition = condition, hitCondition = "4" } },
          disk.breakpoints[file]
        )
        assert.is_nil(vim.uv.fs_stat(require("dapui.breakpoint_store").path(file)))
      end
      check("new")
      local current = edit()
      current("edited")
      current("duplicate")
      check("edited")
      ui.close()
      assert.is_nil(dap.session())
    end, debug.traceback)
    vim.ui.input = input
    if package.loaded.dapui then require("dapui").close() end
    vim.api.nvim_set_current_dir(cwd)
    vim.fn.delete(saved)
    vim.fn.delete(root, "rf")
    assert.is_true(ok, err)
  end)
end)
