describe("custom debugger workspace substitutions", function()
  it("uses the debug root for source-map keys when the invoking cwd differs", function()
    local settings, dap = require("config.settings"), require("dap")
    local root = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(root, "p")
    local source_map = {
      ["${workspaceFolder}/compiled"] = "${workspaceFolder}/src",
      ["${workspaceFolderBasename}/generated"] = "${workspaceFolder}/gen",
    }
    vim.fn.writefile({
      vim.json.encode({
        configurations = {
          {
            name = "Mapped sources",
            type = "codelldb",
            request = "launch",
            sourceMap = source_map,
          },
        },
      }),
    }, root .. "/launch.json")
    local ok, err = pcall(function()
      settings.configure({ debug = { root = root, launch_file = "launch.json" } })
      require("config.dap").setup()
      local config = dap.providers.configs["dap.launch.json"]()[1]
      config = dap.listeners.on_config["dap.expand_variable"](config)
      assert.same({
        [root .. "/compiled"] = root .. "/src",
        [vim.fs.basename(root) .. "/generated"] = root .. "/gen",
      }, config.sourceMap)
    end)
    settings.reset()
    vim.fn.delete(root, "rf")
    assert.is_true(ok, tostring(err))
  end)
end)
