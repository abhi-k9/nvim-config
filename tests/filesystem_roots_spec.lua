local settings = require("config.settings")
local search = require("config.search")
local debug_config = require("config.dap")

describe("filesystem traversal in configured roots", function()
  local root, from, target, sibling, previous, notify
  local posix = vim.fn.has("win32") == 0
  local posix_it = posix and it or pending

  before_each(function()
    previous, notify = vim.fn.getcwd(-1, -1), vim.notify
    settings.reset()
    local tmp = vim.fn.tempname()
    vim.fn.mkdir(tmp .. "/other/build", "p")
    root = vim.fs.normalize(assert(vim.uv.fs_realpath(tmp)), { plain = true })
    target, sibling = root .. "/other/src", root .. "/src"
    for dir, name in pairs({ [target] = "target", [sibling] = "sibling" }) do
      vim.fn.mkdir(dir .. "/.vscode", "p")
      vim.fn.writefile({ name }, dir .. "/sample.txt")
      vim.fn.writefile({
        vim.json.encode({
          configurations = {
            { name = name, type = "cppdbg", request = "launch", cwd = "${workspaceFolder}" },
          },
        }),
      }, dir .. "/.vscode/launch.json")
    end
    if posix then assert(vim.uv.fs_symlink(root .. "/other/build", root .. "/repoAlias")) end
    from = "repoAlias/../src"
    vim.cmd.tabnew()
    vim.cmd.cd(root)
    vim.cmd.tcd(root .. "/other")
    vim.cmd.lcd(sibling)
    settings.configure({
      project = { root = root .. "/" .. from },
      search = { root = "project" },
      debug = { root = "project" },
    })
  end)

  after_each(function()
    settings.reset()
    vim.notify = notify
    vim.cmd("tabclose!")
    vim.cmd.cd(vim.fn.fnameescape(previous))
    vim.fn.delete(root, "rf")
  end)

  local function run(args, cwd)
    local result = vim.system(args, { cwd = cwd, text = true }):wait(5000)
    assert.equals(0, result.code, result.stderr)
    return vim.trim(result.stdout)
  end

  posix_it("reads the file found by the configured Find command", function()
    local opts = search.telescope_options("find")
    local path = run(opts.find_command, opts.cwd)
    assert.same({ "target" }, vim.fn.readfile(opts.cwd .. "/" .. path))
  end)

  posix_it("runs ripgrep in the project and in a callback-provided root", function()
    for _, policy in ipairs({
      "project",
      from,
      function(ctx)
        assert.equals(root, ctx.cwd)
        return from
      end,
    }) do
      local opts = search.telescope_options("grep", false, { grep_root = policy })
      local args = vim.list_extend({ "rg" }, opts.additional_args())
      vim.list_extend(args, { "--no-filename", "target|sibling", "sample.txt" })
      assert.equals("target", run(args, opts.cwd))
    end
  end)

  posix_it("refuses project replacement in the sibling and permits it in the target", function()
    assert.is_nil(search.replace_options())
    assert.is_false(search.replace_accepts_root(root .. "/" .. from, sibling))
    vim.cmd.lcd(target)
    assert.is_table(search.replace_options())
    assert.is_true(search.replace_accepts_root(root .. "/" .. from, target))
    assert.same({ "sibling" }, vim.fn.readfile(sibling .. "/sample.txt"))
  end)

  posix_it("reads the target launch through the installed debugger provider", function()
    require("lazy").load({ plugins = { "nvim-dap" } })
    local configs = require("dap").providers.configs["dap.launch.json"]()
    assert.equals("target", configs[1].name)
    assert.equals(target, configs[1].cwd)
  end)

  posix_it("anchors a relative launch callback before resolving parent components", function()
    local launch = from .. "/.vscode/launch.json"
    settings.configure({
      debug = {
        root = root,
        launch_file = function(base)
          assert.equals(root, base)
          return launch
        end,
      },
    })
    vim.cmd.DapEditLaunch()
    assert.equals("target", vim.json.decode(vim.api.nvim_get_current_line()).configurations[1].name)
    launch = root .. "/" .. from .. "/new % # $HOME [ü]\\a.json"
    assert.equals(target .. "/new % # $HOME [ü]\\a.json", debug_config.launch_file())
    assert.is_nil(vim.uv.fs_stat(debug_config.launch_file()))
    vim.cmd.DapEditLaunch()
    assert.equals(debug_config.launch_file(), vim.api.nvim_buf_get_name(0))
    assert.is_nil(vim.uv.fs_stat(debug_config.launch_file()))
  end)

  posix_it(
    "reports the callback project in WorkspaceInfo and matches per-project settings",
    function()
      local function project()
        return from
      end
      settings.configure({ project = { root = project } })
      local data = require("config.workspace").snapshot()
      assert.equals(target, data.project_root)
      assert.equals(target, data.debug_root)
      assert.equals(target, data.search_roots[1].path)
      assert.is_true(data.replace_unavailable)
      settings.reset() -- the relative callback above is scoped to the original global cwd
      settings.for_project(from, { example = "target" })
      vim.cmd.cd(target)
      assert.equals("target", settings.get("example"))
    end
  )

  posix_it("fails closed on a failing replacement callback or non-directory", function()
    settings.configure({
      search = {
        replace_root = function()
          error("root unavailable")
        end,
      },
    })
    assert.is_nil(search.replace_options())
    assert.is_false(search.replace_accepts_root(nil, nil))
    assert.is_false(search.replace_accepts_root("", ""))
    assert.is_false(search.replace_accepts_root(sibling .. "/sample.txt", sibling .. "/sample.txt"))
    assert.has_error(function()
      settings.resolve(from .. "/sample.txt")
    end)
  end)

  posix_it("does not open a replacement or launch through a missing directory", function()
    local missing = root .. "/missing/../src"
    settings.configure({ project = { root = missing } })
    local warning
    vim.notify = function(msg)
      warning = msg
    end
    assert.is_nil(search.replace_options())
    assert.is_truthy(warning:find("missing", 1, true))
    assert.is_false(search.replace_accepts_root(missing, sibling))
    assert.is_false(search.replace_accepts_root(missing, missing))
    assert.has_error(function()
      search.telescope_options("find")
    end)
    local info = require("config.workspace").snapshot()
    assert.is_truthy(info.project_error)
    assert.is_truthy(info.debug_error)
    assert.is_nil(info.launch_file)
    settings.configure({ debug = { root = root, launch_file = missing .. "/.vscode/launch.json" } })
    local win = vim.api.nvim_get_current_win()
    vim.cmd.DapEditLaunch()
    assert.equals(win, vim.api.nvim_get_current_win())
    assert.matches("Cannot resolve launch file", warning)
  end)

  posix_it("keeps a dedicated Scoper root independent of project.root", function()
    local resolve = require("scoper.session").resolve_root
    for _, policy in ipairs({
      from,
      function(cwd)
        assert.equals(root, cwd)
        return from
      end,
    }) do
      settings.configure({ project = { root = sibling }, scoper = { project = { root = policy } } })
      local opts = require("plugins.scoper")[1].opts()
      assert.equals(sibling, settings.project_root())
      local actual = resolve(opts.project.root, root)
      assert.same({ "target" }, vim.fn.readfile(actual .. "/sample.txt"))
    end
  end)

  posix_it("preserves ordinary symlink identity and literal characters without realpath", function()
    local alias = root .. "/repoAlias"
    local original = vim.uv.fs_realpath
    vim.uv.fs_realpath = function()
      error("unnecessary realpath")
    end
    local ok, err = pcall(function()
      assert.equals(alias, settings.resolve(alias))
      local leaf = [[new $HOME % # [ü]\name]]
      assert.equals(alias .. "/" .. leaf, settings.resolve(alias .. "/" .. leaf))
      assert.is_false(search.replace_accepts_root(alias, root .. "/other/build"))
    end)
    vim.uv.fs_realpath = original
    assert(ok, err)
  end)
end)
