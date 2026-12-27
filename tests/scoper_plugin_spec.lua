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

  it("follows the target buffer's large-file policy when reloading clangd", function()
    local eligible = require("scoper").config.lsp.reattach_filter
    local other = vim.api.nvim_create_buf(true, false)
    vim.b[other].big_file = true
    assert.is_false(eligible(other))
    assert.is_true(eligible(vim.api.nvim_get_current_buf()))
    vim.b[other].big_file = nil
    assert.is_true(eligible(other))
    vim.api.nvim_buf_delete(other, { force = true })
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

  it("inspects another literal path from the command line shortcut", function()
    local dir = vim.fn.tempname()
    local cwd = vim.fn.getcwd(-1, -1)
    local file = "other source.cpp"
    vim.fn.mkdir(dir, "p")
    local ok, err = pcall(function()
      local rows = { { file = file, directory = dir, arguments = { "fixture", "-DOTHER_UNIT" } } }
      vim.fn.writefile({ vim.json.encode(rows) }, dir .. "/compile_commands.json")
      vim.cmd.cd(vim.fn.fnameescape(dir))
      local keys = vim.keycode([[<Space>cIother\ source.cpp<CR>]])
      vim.api.nvim_feedkeys(keys, "mx", false)
      assert.equals("scoper", vim.bo.filetype)
      assert(vim.wait(5000, function()
        local text = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
        return text:find("OTHER_UNIT", 1, true) ~= nil
      end))
    end)
    if vim.bo.filetype == "scoper" then vim.fn.maparg("q", "n", false, true).callback() end
    vim.cmd.cd(vim.fn.fnameescape(cwd))
    vim.fn.delete(dir, "rf")
    assert(ok, err)
  end)

  it("inspects database records privately, independent of clangd and the source draft", function()
    local api = vim.api
    local function lines()
      return table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
    end
    local function keys(input)
      api.nvim_feedkeys(input, "mx", false)
    end
    local original, cwd = api.nvim_get_current_buf(), vim.fn.getcwd(-1, -1)
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local source = api.nvim_create_buf(true, false)
    local view, summary
    local ok, err = pcall(function()
      local name = "unit [1].cpp"
      local records = {}
      for _, flag in ipairs({ "-DTEST_CANARY_ONE", "-DTEST_CANARY_TWO" }) do
        table.insert(records, {
          directory = dir,
          file = name,
          arguments = { "fixture-compiler", flag, "-c", name },
        })
      end
      vim.fn.writefile({ vim.json.encode(records) }, dir .. "/compile_commands.json")
      vim.cmd.cd(vim.fn.fnameescape(dir))
      api.nvim_buf_set_name(source, dir .. "/" .. name)
      api.nvim_set_current_buf(source)
      api.nvim_set_current_line("draft")
      local workspace = require("config.workspace")
      local report = table.concat(workspace.lines(workspace.snapshot()), "\n")
      assert.matches(":ClangCompileInfo", report)
      assert.is_nil(report:find("TEST_CANARY"))
      keys(" ci")
      view = api.nvim_get_current_buf()
      assert.is_not.equals(source, view)
      assert(
        vim.wait(5000, function()
          return lines():find("TEST_CANARY_ONE", 1, true) ~= nil
        end),
        lines()
      )
      assert.is_true(vim.bo.readonly)
      keys("]c")
      assert.matches("TEST_CANARY_TWO", lines())
      -- Exercise the real report writer with sensitive text in the focused float.
      summary = assert(require("config.diagnostics").share())
      local shared = table.concat(vim.fn.readfile(summary), "\n")
      assert.matches("Neovim:", shared)
      assert.is_nil(shared:find("TEST_CANARY"))
      assert.is_nil(shared:find(name, 1, true))
      keys("[c")
      assert.matches("TEST_CANARY_ONE", lines())
      keys("q")
      assert.equals(source, api.nvim_get_current_buf())
      assert.is_false(api.nvim_buf_is_valid(view))
      assert.equals("draft", api.nvim_get_current_line())
      assert.is_true(vim.bo.modified)
    end)
    if summary then vim.fn.delete(summary) end
    if view and view ~= source and api.nvim_buf_is_valid(view) then
      api.nvim_buf_delete(view, { force = true })
    end
    api.nvim_set_current_buf(original)
    api.nvim_buf_delete(source, { force = true })
    vim.cmd.cd(vim.fn.fnameescape(cwd))
    vim.fn.delete(dir, "rf")
    if not ok then error(err) end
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
