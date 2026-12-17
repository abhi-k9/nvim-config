describe("pre-init scoped option overrides", function()
  it("preserves each explicit scope before applying machine settings", function()
    local result = vim
      .system({ vim.v.progpath, "--headless", "-u", "NONE", "-l", "-" }, {
        text = true,
        stdin = [[
          vim.opt.rtp:prepend(vim.fn.getcwd())
          vim.cmd("setlocal shiftwidth=6")
          vim.cmd("setglobal tabstop=5")
          vim.cmd("setglobal scrolloff=4")
          vim.cmd("setlocal scrolloff=0")
          vim.cmd("setlocal nonumber")
          local settings = require("config.settings")
          vim.g.config_local_file = false
          settings.bootstrap(vim.fn.getcwd())
          require("config.options")
          settings.apply_options()
          assert(vim.bo.shiftwidth == 6 and vim.go.shiftwidth == 2, "buffer-local indent")
          assert(vim.bo.tabstop == 2 and vim.go.tabstop == 5, "global indent")
          assert(vim.wo.scrolloff == 0 and vim.go.scrolloff == 4, "distinct scroll margins")
          assert(not vim.wo.number and vim.go.number, "explicit window-local false")
          settings.configure({ options = { sw = 3 } })
          settings.apply_options()
          assert(vim.bo.shiftwidth == 3 and vim.go.shiftwidth == 3, "machine override")
          io.stdout:write("Scoped overrides verified")
        ]],
      })
      :wait(10000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, result.stderr)
    assert.matches("Scoped overrides verified", result.stdout)
  end)
end)
