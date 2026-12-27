describe("numbered shell windows", function()
  -- The portable smoke runner exercises this fixture with an attached
  -- Windows UI. Here the real shell also confirms it can still accept input.
  local shell_it = vim.fn.has("win32") == 0 and it or pending
  shell_it("reuses the surviving split without disturbing a modified editor", function()
    local path = vim.fn.tempname()
    vim.cmd('3TermExec cmd="echo ready" direction=horizontal open=0')
    local shell = assert(require("toggleterm.terminal").get(3))
    local ok, err = pcall(function()
      dofile("tests/fixtures/terminal_window.lua")(shell)
      shell:write("echo alive > " .. vim.fn.shellescape(path))
      assert.is_true(vim.wait(3000, function()
        return vim.fn.filereadable(path) == 1 and vim.fn.readfile(path)[1] == "alive"
      end))
    end)
    shell:write("exit")
    assert.is_true(vim.wait(3000, function()
      return shell.exit_code ~= nil
    end))
    shell:shutdown()
    vim.fn.delete(path)
    assert.is_true(ok, tostring(err))
  end)

  shell_it("keeps an unfocused reader in place until an explicit numbered send", function()
    local api = vim.api
    local origin = api.nvim_get_current_win()
    vim.cmd('4TermExec cmd="seq 180" direction=horizontal')
    local shell = assert(require("toggleterm.terminal").get(4))
    local job, buf, win = shell.job_id, shell.bufnr, shell.window
    local function rendered(line)
      return vim.wait(3000, function()
        return vim.tbl_contains(api.nvim_buf_get_lines(buf, 0, -1, false), line)
      end)
    end
    local ok, err = pcall(function()
      assert.is_true(rendered("180"))
      api.nvim_win_set_cursor(win, { 30, 0 })
      -- Simulate asynchronous output without asking Toggleterm to submit
      -- a command. Only the shell can produce the expanded marker.
      vim.fn.chansend(job, "echo output-$((20+22))\n")
      assert.is_true(rendered("output-42"))
      assert.equals(30, api.nvim_win_get_cursor(win)[1])
      require("toggleterm").exec({ "echo start", "echo paste-$((20+23))" }, {
        id = 4,
        open = false,
        bracketed_paste = true,
      })
      assert.is_true(rendered("paste-43"))
      assert.equals(api.nvim_buf_line_count(buf), api.nvim_win_get_cursor(win)[1])
      assert.equals(origin, api.nvim_get_current_win())
      assert.equals(job, shell.job_id)
    end)
    shell:shutdown()
    assert.is_true(vim.fn.jobwait({ job }, 3000)[1] ~= -1)
    assert.is_true(ok, tostring(err))
  end)
end)
