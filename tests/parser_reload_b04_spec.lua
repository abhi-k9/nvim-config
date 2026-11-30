describe("queued startup parser installation", function()
  it("installs only the selection from the current setup after a reload", function()
    local tooling = require("config.tooling")
    local ts, ready, auto =
      package.loaded["nvim-treesitter"], tooling.parsers_ready, vim.g.treesitter_auto_install
    local installs = {}
    package.loaded["nvim-treesitter"] = {
      setup = function() end,
      install = function(parsers)
        installs[#installs + 1] = parsers
        return { await = function() end }
      end,
    }
    tooling.parsers_ready = function()
      return true
    end
    vim.g.treesitter_auto_install = true
    local ok, err = pcall(function()
      for _, parsers in ipairs({ { "lua" }, {}, { "c" } }) do
        dofile("lua/plugins/treesitter.lua")[1].config(nil, { parsers = parsers })
      end
      assert.is_true(vim.wait(1000, function()
        return vim.deep_equal(installs[#installs], { "c" })
      end))
      assert.same({ { "c" } }, installs)
      assert.equals(
        1,
        #vim.api.nvim_get_autocmds({ group = "user_treesitter", event = "FileType" })
      )
    end)
    package.loaded["nvim-treesitter"], tooling.parsers_ready, vim.g.treesitter_auto_install =
      ts, ready, auto
    assert.is_true(ok, tostring(err))
  end)
end)
