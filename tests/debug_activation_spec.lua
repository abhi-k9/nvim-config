describe("debugger first activation", function()
  it("applies local policies before real nvim-dap providers and fallbacks activate", function()
    local Settings = require("config.settings")
    local root = vim.fs.normalize(vim.fn.tempname(), { plain = true })
    local old_pause = vim.g.dap_pause_pick_thread
    vim.fn.mkdir(root, "p")
    vim.fn.writefile({
      vim.json.encode({
        configurations = {
          {
            name = "Workspace launch",
            type = "custom",
            request = "launch",
            cwd = "${workspaceFolder}",
          },
        },
      }),
    }, root .. "/debug.json")
    Settings.configure({
      project = { root = root },
      debug = {
        root = "project",
        launch_file = "debug.json",
        pause_pick_thread = true,
        adapters = { custom = { type = "executable", command = "/custom/native-adapter" } },
        configurations = {
          cpp = { { name = "Custom native", type = "custom", request = "launch" } },
        },
      },
    })
    vim.g.dap_pause_pick_thread = nil
    local ok, err = pcall(function()
      assert.is_nil(package.loaded.dap)
      require("lazy").load({ plugins = { "nvim-dap" } })
      local dap = require("dap")
      assert.is_true(vim.g.dap_pause_pick_thread)
      assert.equals("/custom/native-adapter", dap.adapters.custom.command)
      assert.equals(1, #dap.configurations.cpp)
      assert.equals("Custom native", dap.configurations.cpp[1].name)
      local configurations = dap.providers.configs["dap.launch.json"]()
      assert.equals("Workspace launch", configurations[1].name)
      assert.equals(root, configurations[1].cwd)
    end)
    Settings.reset()
    vim.g.dap_pause_pick_thread = old_pause
    vim.fn.delete(root, "rf")
    if not ok then error(err) end
  end)

  it("retains the real stock provider's invocation-time cwd discovery without overrides", function()
    local Settings = require("config.settings")
    Settings.reset()
    require("lazy").load({ plugins = { "nvim-dap" } })
    local dap = require("dap")
    require("config.dap").setup()
    local previous, base = vim.fn.getcwd(), vim.fs.normalize(vim.fn.tempname(), { plain = true })
    for _, name in ipairs({ "first", "second" }) do
      vim.fn.mkdir(base .. "/" .. name .. "/.vscode", "p")
      vim.fn.writefile({
        vim.json.encode({
          configurations = {
            { name = name, type = "cppdbg", request = "launch", cwd = "${workspaceFolder}" },
          },
        }),
      }, base .. "/" .. name .. "/.vscode/launch.json")
    end
    local ok, err = pcall(function()
      for _, name in ipairs({ "first", "second" }) do
        vim.api.nvim_set_current_dir(base .. "/" .. name)
        local configs = dap.providers.configs["dap.launch.json"]()
        assert.equals(name, configs[1].name)
        -- The original provider leaves workspace expansion to nvim-dap.
        assert.equals("${workspaceFolder}", configs[1].cwd)
      end
    end)
    vim.api.nvim_set_current_dir(previous)
    vim.fn.delete(base, "rf")
    Settings.reset()
    if not ok then error(err) end
  end)

  it("removes just the generated launches when fallbacks are turned off", function()
    local settings = require("config.settings")
    local dap, config = require("dap"), require("config.dap")
    settings.reset()
    config.setup()
    local c, rust = dap.configurations.c, dap.configurations.rust
    assert.equals("cppdbg", c[1].type)
    assert.equals("cppdbg", rust[1].type)
    assert.is_false(rawequal(c[1], rust[1]))
    local custom = { name = "My launch", type = "cppdbg", request = "launch" }
    table.insert(c, custom)
    settings.configure({ debug = { fallbacks = false } })
    config.setup()
    assert.same({ custom }, c)
    assert.same({}, rust)
    table.remove(c)
    settings.reset()
    config.setup()
  end)

  it("toggles inline debugger values off and back on with <leader>dv", function()
    vim.cmd.DapVirtualTextEnable()
    local virtual_text = require("nvim-dap-virtual-text")
    local keys = vim.keycode("<leader>dv")
    assert.is_true(virtual_text.is_enabled())
    vim.api.nvim_feedkeys(keys, "xt", false)
    assert.is_false(virtual_text.is_enabled())
    vim.api.nvim_feedkeys(keys, "xt", false)
    assert.is_true(virtual_text.is_enabled())
  end)
end)
