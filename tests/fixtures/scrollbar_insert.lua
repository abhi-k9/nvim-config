-- Run the same input loop in the host suite and on the native smoke runners.
return function(repo, init, batches)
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
    vim.rpcrequest(editor.id, "nvim_ui_attach", 92, 32, { rgb = true })
    wait_for([[vim.g.scrollview_enabled and vim.fn.exists(":ScrollViewToggle") == 2]])
    rpc.eval(
      editor,
      [[
      local api = vim.api
      vim.cmd.enew()
      api.nvim_buf_set_lines(0, 0, -1, false, vim.tbl_map(tostring, vim.fn.range(1, 300)))
      function star()
        local right = vim.fn.win_screenpos(0)[2] + api.nvim_win_get_width(0) - 1
        for row = 1, vim.o.lines do
          if vim.fn.screenstring(row, right) == "*" then return row end
        end
      end
      function hooks()
        return #api.nvim_get_autocmds({event = "TextChangedI"})
      end
    ]]
    )
    -- Warm insert plugins and establish a visible last change in this draft.
    press("270GAx", [[vim.fn.getline(270) == "270x" and vim.fn.mode() == "i"]])
    press("<Esc>", [[vim.fn.mode() == "n" and star() and star() > 20]])
    local before = rpc.eval(
      editor,
      [[
      tick = vim.b.changedtick
      leaves = 0
      vim.api.nvim_create_autocmd("InsertLeave", {
        group = vim.api.nvim_create_augroup("test_empty_insert", {}),
        callback = function() leaves = leaves + 1 end,
      })
      return hooks()
    ]]
    )
    -- Wait for every exit. Normal mode alone can also mean input hasn't run.
    for batch = 1, batches or 1 do
      press("30G" .. ("i<Esc>a<Esc>A<Esc>"):rep(20), "leaves == " .. batch * 60)
    end
    local after = rpc.eval(
      editor,
      [[
      vim.api.nvim_del_augroup_by_name("test_empty_insert")
      assert(tick == vim.b.changedtick and vim.fn.line("'.") == 270)
      return hooks()
    ]]
    )
    assert(before == after, ("TextChangedI handlers grew from %d to %d"):format(before, after))
    wait_for("star() and star() > 20")
    press("Aq", [[vim.fn.mode() == "i" and star() and star() < 8]])
    press("<Esc>", [[vim.fn.mode() == "n" and vim.fn.getline(30) == "30q"]])
    rpc.eval(editor, "vim.cmd('ScrollViewToggle latestchange')")
    wait_for("not star()")
    press("240GRz<Esc>", [[vim.fn.getline(240):find("z") and vim.fn.mode() == "n"]])
    rpc.eval(editor, "vim.cmd('ScrollViewToggle latestchange')")
    wait_for("star() and star() > 20")
  end, debug.traceback)
  rpc.stop(editor)
  if not ok then error(err) end
end
