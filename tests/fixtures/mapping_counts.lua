-- Use a second editor so the parent can send real input while WhichKey
-- is reading a prefix. Both the host suite and native smoke use this UI.
return function(repo, init)
  local rpc = dofile(repo .. "/tests/fixtures/embedded.lua")
  local editor = rpc.start({ vim.v.progpath, "--embed", "-i", "NONE", "-n", "-u", init }, {
    env = { NVIM_OFFLINE = "1" },
  })
  local function wait_for(condition)
    assert(rpc.wait_for(editor, "return " .. condition, 5000, 10), condition)
  end
  local function press(keys, condition)
    rpc.keys(editor, keys)
    wait_for(condition)
  end

  local ok, err = xpcall(function()
    vim.rpcrequest(editor.id, "nvim_ui_attach", 110, 36, { rgb = true })
    wait_for([[package.loaded["which-key.state"] ~= nil]])
    rpc.eval(
      editor,
      [[
      local buf = vim.api.nvim_get_current_buf()
      vim.api.nvim_buf_set_name(buf, vim.fn.tempname() .. ".txt")
      local lines, entries = {}, {}
      for i = 1, 6 do
        lines[i] = "result " .. i
        entries[i] = { bufnr = buf, lnum = i, text = lines[i] }
      end
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
      vim.bo.modified = false
      vim.fn.setqflist(entries)
      vim.cmd.cc(1)
      function at_result(n)
        return vim.api.nvim_get_current_buf() == buf and vim.fn.line(".") == n
      end
    ]]
    )
    press("3]q", "at_result(4)")
    press("2[q", "at_result(2)")
    assert(rpc.eval(editor, "return package.loaded.trouble == nil"))
    rpc.eval(editor, "vim.cmd.cc(1)")
    press(" xq", [[vim.bo.filetype == "trouble" and vim.fn.line("$") == 7]])
    press("2G", [[vim.fn.getline("."):find("result 1")]])
    press("3]]", [[vim.fn.getline("."):find("result 4")]])
    press("2[[", [[vim.fn.getline("."):find("result 2")]])
    press("2G<Esc>", "at_result(1)")
    press("3]q", "at_result(4)")
    press("2[q", "at_result(2)")

    rpc.eval(
      editor,
      [[
      require("trouble").close()
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      hits = {}
      vim.keymap.set("x", "<leader>M", function()
        hits[#hits + 1] = { vim.v.count, vim.v.register, vim.fn.mode(), vim.fn.line("v"), vim.fn.line(".") }
      end, { buffer = 0, desc = "Capture selection" })
      function ready()
        return require("which-key").is_trigger(vim.fn.maparg("<leader>", "x", false, true))
      end
    ]]
    )
    press("Vj", [[vim.fn.mode() == "V" and at_result(2) and ready()]])
    -- Batched input can bypass the trigger. Observe it before sending M.
    press("5 ", [[require("which-key.state").state ~= nil]])
    rpc.keys(editor, "M")
    wait_for("#hits > 0")
    local hits = rpc.eval(editor, "return hits")
    assert(vim.deep_equal(hits, { { 5, '"', "V", 1, 2 } }), vim.inspect(hits))
    press("<Esc>", [[vim.fn.mode() == "n"]])
    rpc.quit(editor)
  end, debug.traceback)
  rpc.stop(editor)
  if not ok then error(err) end
end
