local drain = dofile("tests/fixtures/drain.lua")
describe("Scoper build indicator", function()
  local api = vim.api
  local cwd, root, cols
  before_each(function()
    cols = vim.o.columns
    vim.o.columns = 150
    cwd = vim.fn.getcwd(-1, -1)
    root = vim.fn.tempname()
    for _, dir in ipairs({ "one/build", "one/out", "two/build", "empty" }) do
      vim.fn.mkdir(root .. "/" .. dir, "p")
      if dir ~= "empty" then
        vim.fn.writefile({ "[]" }, root .. "/" .. dir .. "/compile_commands.json")
      end
    end
  end)
  after_each(function()
    vim.cmd.cd(vim.fn.fnameescape(cwd))
    vim.o.columns = cols
    vim.fn.delete(root, "rf")
  end)

  local function expect(label, text)
    assert(
      vim.wait(2000, function()
        return label() == text
      end, 10),
      ("expected %q, got %q"):format(text, label())
    )
  end

  it("follows manual and discovered selections across projects, leaving redraws cold", function()
    local label = require("config.build_label").setup(true)
    vim.cmd.cd(vim.fn.fnameescape(root .. "/one"))
    expect(label, "dir:build") -- Legacy boolean mode uses the first match.
    vim.cmd.ScoperDatabase("out")
    expect(label, "dir:out")
    vim.cmd.ScoperDatabase("missing")
    expect(label, "DB:!")
    vim.cmd.cd(vim.fn.fnameescape(root .. "/two"))
    expect(label, "dir:build")
    vim.cmd.cd(vim.fn.fnameescape(root .. "/empty"))
    assert(vim.wait(1000, function()
      return require("scoper").snapshot().root:find("empty$") ~= nil
    end))
    expect(label, "")
    assert.equals(1, #api.nvim_get_autocmds({
      group = "config_build_label",
      event = "User",
      pattern = "ScoperChanged",
    }))
  end)

  it("distinguishes a saved inspector choice from a managed clangd build", function()
    local scoper = require("scoper")
    local original = vim.deepcopy(scoper.config)
    local ok, err = pcall(function()
      vim.cmd.cd(vim.fn.fnameescape(root .. "/one"))
      local label = require("config.build_label").setup(false)
      for _, mode in ipairs({ "native", "disabled" }) do
        scoper.patch({ lsp = { mode = mode } })
        vim.cmd.ScoperDatabase("out")
        expect(label, "DB:saved")
        local workspace = require("config.workspace")
        local report = table.concat(workspace.lines(workspace.snapshot()), "\n")
        assert.matches(":ClangCompileInfo", report)
        assert.matches("Resolved database: %(none%)", report)
        vim.cmd("ScoperDatabase!")
        expect(label, "")
      end
    end)
    scoper.setup(original)
    assert(ok, err)
  end)

  it("distinguishes named databases in one directory and keeps unsuitable names private", function()
    local label = require("config.build_label").setup(false)
    vim.cmd.cd(vim.fn.fnameescape(root .. "/one"))
    for name, display in pairs({
      ["debug.json"] = "db:debug.json",
      ["release.json"] = "db:release.json",
      ["not%a_format.json"] = "DB:selected",
      ["this-name-is-deliberately-long.json"] = "DB:selected",
    }) do
      local path = root .. "/one/out/" .. name
      vim.fn.writefile({ "[]" }, path)
      require("scoper").select_database(path)
      expect(label, display)
    end
    vim.cmd("ScoperDatabase!")
    expect(label, "dir:build")
  end)

  it("refreshes a missing named selection when the editor creates it", function()
    local label = require("config.build_label").setup(false)
    vim.cmd.cd(vim.fn.fnameescape(root .. "/one"))
    local path = root .. "/one/out/generated.json"
    require("scoper").select_database(path)
    expect(label, "DB:!")
    vim.fn.writefile({ "[]" }, path)
    api.nvim_exec_autocmds("BufWritePost", { group = "config_build_label", pattern = path })
    expect(label, "db:generated.json")
  end)

  it("reads public build metadata once per refresh and never inspects during redraw", function()
    local scoper = require("scoper")
    local original, inspect = scoper.build_status, scoper.compile_info
    local calls, reads = 0, 0
    local ok, err = pcall(function()
      vim.cmd.cd(vim.fn.fnameescape(root .. "/one"))
      scoper.build_status = function()
        calls = calls + 1
        return original()
      end
      scoper.compile_info = function()
        reads = reads + 1
      end
      local label = require("config.build_label").setup(true)
      expect(label, "dir:build")
      assert.equals(1, calls)
      api.nvim_exec_autocmds(
        "BufWritePost",
        { group = "config_build_label", pattern = root .. "/unrelated.json" }
      )
      for _ = 1, 100 do
        assert.equals("dir:build", label())
      end
      assert.equals(1, calls)
      assert.equals(0, reads)
    end)
    scoper.build_status, scoper.compile_info = original, inspect
    assert(ok, err)
  end)

  it("discards a deferred inspector click after the same buffer was renamed", function()
    local build = require("config.build_label")
    local calls = 0
    local previous = api.nvim_get_current_buf()
    local source = api.nvim_create_buf(true, false)
    api.nvim_buf_set_name(source, root .. "/one/before.cpp")
    api.nvim_set_current_buf(source)
    api.nvim_buf_create_user_command(source, "ClangCompileInfo", function()
      calls = calls + 1
    end, {})
    local ok, err = pcall(function()
      build.on_click(1, "r")
      api.nvim_buf_set_name(source, root .. "/one/after.cpp")
      drain()
      assert.equals(0, calls)
      build.on_click(1, "r")
      drain()
      assert.equals(1, calls)
    end)
    api.nvim_set_current_buf(previous)
    api.nvim_buf_delete(source, { force = true })
    assert(ok, err)
  end)

  it(
    "opens the panel or the active file's inspector from the installed Lualine component",
    function()
      local dir = root .. "/one"
      local file = dir .. "/unit.cpp"
      local rows = { { file = file, directory = dir, arguments = { "fixture", "-DCLICK_TEST" } } }
      vim.fn.writefile({ vim.json.encode(rows) }, dir .. "/build/compile_commands.json")
      vim.cmd.cd(vim.fn.fnameescape(dir))
      local original = api.nvim_get_current_buf()
      local source = api.nvim_create_buf(true, false)
      api.nvim_buf_set_name(source, file)
      api.nvim_set_current_buf(source)
      local ok, err = pcall(function()
        require("lazy").load({ plugins = { "lualine.nvim" } })
        local lualine = require("lualine")
        local component = lualine.get_config().sections.lualine_x[1]
        expect(component[1], "dir:build")
        local function bar()
          return api.nvim_eval_statusline(lualine.statusline(true), { maxwidth = 150 }).str
        end
        assert.is_truthy(bar():find("dir:build", 1, true))
        local function close()
          vim.fn.maparg("q", "n", false, true).callback()
          assert.equals(source, api.nvim_get_current_buf())
        end
        component.on_click(1, "l", "")
        assert(vim.wait(2000, function()
          return vim.bo.filetype == "scoper"
        end))
        assert.is_function(vim.fn.maparg("b", "n", false, true).callback)
        close()
        component.on_click(1, "r", "")
        assert(vim.wait(5000, function()
          local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
          return text:find("CLICK_TEST", 1, true) ~= nil
        end))
        assert.is_nil(bar():find("CLICK_TEST", 1, true))
        close()

        -- Run the deferred click after a buffer switch, then drain the queue.
        component.on_click(1, "r", "")
        api.nvim_set_current_buf(original)
        drain()
        assert.equals(original, api.nvim_get_current_buf())
      end)
      if vim.bo.filetype == "scoper" then vim.fn.maparg("q", "n", false, true).callback() end
      api.nvim_set_current_buf(original)
      api.nvim_buf_delete(source, { force = true })
      assert(ok, err)
    end
  )
end)
