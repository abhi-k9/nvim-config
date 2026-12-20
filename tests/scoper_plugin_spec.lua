describe("Scoper integration", function()
  it("loads a single runtime at the revision shared by Lazy and the standalone tests", function()
    local plugin = require("lazy.core.config").plugins["scoper-lua"]
    local lock = vim.json.decode(table.concat(vim.fn.readfile("lazy-lock.json"), "\n"))
    assert.equals(lock["scoper-lua"].commit, plugin.commit)
    assert.equals(plugin.commit, require("lazy.manage.git").info(plugin.dir).commit)

    local scripts = vim.api.nvim_get_runtime_file("plugin/scoper.lua", true)
    assert.equals(1, #scripts)
    local function from_plugin(path, relative)
      local expected = assert(vim.uv.fs_realpath(plugin.dir .. "/" .. relative))
      assert.equals(expected, vim.uv.fs_realpath(path))
    end
    from_plugin(scripts[1], "plugin/scoper.lua")
    from_plugin(debug.getinfo(require("scoper").setup, "S").source:sub(2), "lua/scoper/init.lua")
  end)

  it("uses the Neovim worker and automatic clangd filtering by default", function()
    local config = require("scoper").config
    assert.is_false(config.executable)
    assert.is_true(config.lsp.clangd)
    assert.same({ "**/node_modules/**", "**/.git/**", "**/target/**" }, config.default_excludes)
    assert.equals(require("config.settings").project_root(), config.project.root())
  end)

  it("follows a tab directory promoted to global cwd without a DirChanged event", function()
    local scoper = require("scoper")
    local original = vim.fn.getcwd(-1, -1)
    local project = vim.fn.tempname()
    assert.equals(1, vim.fn.mkdir(project, "p"))
    local function active()
      return assert(vim.uv.fs_realpath(scoper.status_snapshot().root))
    end
    local ok, err = pcall(function()
      vim.cmd.tcd(vim.fn.fnameescape(project))
      assert.equals(vim.uv.fs_realpath(original), active())
      -- Same effective directory. Some versions skip the global event.
      vim.cmd.cd(vim.fn.fnameescape(project))
      assert.equals(vim.uv.fs_realpath(project), active())
      vim.cmd.ScoperReload()
      assert.equals(vim.uv.fs_realpath(project), active())
    end)
    vim.cmd.cd(vim.fn.fnameescape(original))
    vim.fn.delete(project, "rf")
    if not ok then error(err) end
  end)

  it("reconciles a missed directory change before installing the LSP hooks", function()
    require("lazy").load({ plugins = { "nvim-lspconfig" } })
    local configure = dofile("lua/plugins/lsp.lua")[1].config
    local original, project = vim.fn.getcwd(-1, -1), vim.fn.tempname()
    assert.equals(1, vim.fn.mkdir(project, "p"))
    local ok, err = pcall(function()
      -- A picker can change the effective project before the first FileType.
      vim.cmd("noautocmd cd " .. vim.fn.fnameescape(project))
      configure()
      assert.equals(
        vim.uv.fs_realpath(project),
        vim.uv.fs_realpath(require("scoper").snapshot().root)
      )
      local hooks = vim.api.nvim_get_autocmds({
        group = "scoper_lsp_auto",
        event = "User",
        pattern = "ScoperChanged",
      })
      assert.equals(1, #hooks)
    end)
    vim.cmd.cd(vim.fn.fnameescape(original))
    vim.fn.delete(project, "rf")
    if not ok then error(err) end
  end)

  it("opens the installed Scoper panel from the workspace mapping", function()
    assert.equals("<cmd>scopershow<cr>", vim.fn.maparg("<leader>wp", "n"):lower())
    vim.cmd.ScoperShow()
    assert.equals("scoper", vim.bo.filetype)
    assert.is_function(vim.fn.maparg("b", "n", false, true).callback)
    vim.fn.maparg("q", "n", false, true).callback()
  end)

  it("registers exactly the Scoper commands advertised on the plugin sheet", function()
    local sheet = table.concat(vim.fn.readfile("docs/cheatsheets/plugins.html"), "\n")
    local documented, registered = {}, {}
    for name in sheet:gmatch(":(Scoper%u%w*)") do
      documented[name] = true
    end
    for name in pairs(vim.api.nvim_get_commands({ builtin = false })) do
      if name:match("^Scoper%u") then registered[name] = true end
    end
    assert.same(documented, registered)
  end)
end)
