describe("fold views in restored sessions", function()
  it("restores each split before delayed folding ranges arrive", function()
    local root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    local ok, err = pcall(function()
      for _, phase in ipairs({ "save", "restore" }) do
        local result = vim
          .system({
            vim.v.progpath,
            "--headless",
            "-u",
            "NONE",
            "-i",
            "NONE",
            "-n",
            "-l",
            "tests/fixtures/fold_session.lua",
            root,
            phase,
          }, { text = true })
          :wait(15000)
        assert.equals(0, result.signal, phase .. " " .. result.stderr)
        assert.equals(0, result.code, phase .. " " .. result.stderr)
      end
    end)
    vim.fn.delete(root, "rf")
    assert.is_true(ok, tostring(err))
  end)
end)
