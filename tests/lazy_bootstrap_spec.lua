describe("unusable lazy.nvim destination", function()
  it("reports a dangling manager link before attempting to download anything", function()
    local result = vim
      .system({ vim.v.progpath, "--headless", "-u", "NONE", "-l", "-" }, {
        text = true,
        stdin = [[
          local root = vim.fn.tempname()
          vim.env.XDG_DATA_HOME = root
          local path = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
          -- Model a dangling link even on Windows without symlink privileges.
          local lstat = vim.uv.fs_lstat
          vim.uv.fs_lstat = function(name, ...)
            if name == path then return { type = "link" } end
            return lstat(name, ...)
          end
          vim.fn.system = function() error("unexpected bootstrap download") end
          dofile("lua/config/lazy.lua")
          local messages = vim.api.nvim_exec2("messages", { output = true }).output
          assert(messages:find(path, 1, true) and messages:find("move", 1, true), messages)
          io.stdout:write("Unusable manager verified")
        ]],
      })
      :wait(10000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, result.stderr)
    assert.matches("Unusable manager verified", result.stdout)
  end)
end)
