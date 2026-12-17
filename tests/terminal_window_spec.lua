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
end)
