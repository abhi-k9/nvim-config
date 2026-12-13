local Settings = require("config.settings")
local Search = require("config.search")

describe("search and session policies", function()
  local root, previous, old_select, old_notify

  before_each(function()
    Settings.reset()
    previous, root = vim.fn.getcwd(), vim.fn.tempname()
    old_select, old_notify = vim.ui.select, vim.notify
    vim.fn.mkdir(root .. "/project/src", "p")
    vim.fn.mkdir(root .. "/other", "p")
    vim.cmd.cd(vim.fn.fnameescape(root .. "/project"))
  end)

  after_each(function()
    Settings.reset()
    vim.ui.select, vim.notify = old_select, old_notify
    vim.cmd("silent! %bwipeout!")
    vim.cmd.cd(vim.fn.fnameescape(previous))
    vim.fn.delete(root, "rf")
  end)

  it("matches whole literal directory components without hiding similar names", function()
    local patterns = Search.component_patterns({ ".git", "node_modules", "[vendor]" })
    local function hidden(path)
      return vim.iter(patterns):any(function(pattern)
        return path:find(pattern) ~= nil
      end)
    end
    for _, path in ipairs({ ".git/config", "src/node_modules/a.js", "src/[vendor]/a.c" }) do
      assert.is_true(hidden(path), path)
    end
    assert.equals(vim.fn.has("win32") == 1, hidden([[keep\node_modules\notes.txt]]))
    for _, path in ipairs({ "vendor.git/config", "src/my_node_modules/a.js", "vendor/a.c" }) do
      assert.is_false(hidden(path), path)
    end
  end)

  it("keeps backend defaults while honoring false and empty overrides", function()
    assert.same({ ".git", "node_modules" }, Search.visibility("telescope", "find").exclude_dirs)
    assert.same({ ".git", ".jj" }, Search.visibility("fzf", "find").exclude_dirs)
    Settings.configure({
      search = { hidden = false, exclude_dirs = {}, explorer = { hidden = true } },
    })
    assert.is_false(Search.visibility("telescope", "find").hidden)
    assert.is_true(Search.visibility("explorer", "find").hidden)
    assert.same({}, Search.visibility("fzf", "find").exclude_dirs)
  end)

  it("uses safe defaults for invalid JSON visibility flags and exclusion lists", function()
    local path = root .. "/local.json"
    vim.fn.writefile(
      { '{"search":{"hidden":"false","follow_links":null,"exclude_dirs":null}}' },
      path
    )
    assert.is_true(Settings.load(path))
    local opts = Search.telescope_options("grep")
    assert.is_false(opts.hidden)
    assert.is_false(opts.follow)
    assert.is_false(vim.tbl_contains(opts.additional_args(), "--follow"))
    assert.same(
      { ".DS_Store", "thumbs.db", "node_modules" },
      Search.visibility("explorer", "find").exclude_dirs
    )
    Settings.for_project(
      root,
      { search = { fzf = { follow_links = "false", exclude_dirs = { bad = true } } } }
    )
    local fzf = Search.visibility("fzf", "find")
    assert.is_false(fzf.follow_links)
    assert.same({ ".git", ".jj" }, fzf.exclude_dirs)
  end)

  it("takes a single search settings snapshot per picker invocation", function()
    Settings.configure({ search = { root = "project", grep_root = "cwd" } })
    local get, reads = Settings.get, 0
    Settings.get = function(path, ...)
      if path:match("^search") then reads = reads + 1 end
      return get(path, ...)
    end
    local ok, result = pcall(Search.telescope_options, "grep")
    Settings.get = get
    assert.is_true(ok, tostring(result))
    assert.equals(1, reads)
  end)

  it("resolves visibility from a single fresh project overlay per request", function()
    Settings.configure({ search = { hidden = true, follow_links = true, exclude_dirs = { "out" } } })
    Settings.for_project(root, { search = { telescope = { hidden = false, exclude_dirs = {} } } })
    local get, reads = Settings.get, 0
    Settings.get = function(...)
      reads = reads + 1
      return get(...)
    end
    local ok, policy = pcall(Search.visibility, "telescope", "find")
    Settings.get = get
    assert.is_true(ok, tostring(policy))
    assert.same(
      { hidden = false, respect_gitignore = true, follow_links = true, exclude_dirs = {} },
      policy
    )
    assert.equals(1, reads)
    Settings.for_project(root, { search = { follow_links = false } })
    local updated = Search.visibility("telescope", "find")
    assert.is_true(updated.hidden)
    assert.is_false(updated.follow_links)
    assert.same({ "out" }, updated.exclude_dirs)
  end)

  it("resolves command roots on invocation under a window-local cwd", function()
    local project = root .. "/project"
    vim.cmd.edit(vim.fn.fnameescape(project .. "/src/a.c"))
    Settings.configure({
      project = { root = project },
      search = { find_root = "project", grep_root = "file" },
    })
    vim.cmd.lcd(vim.fn.fnameescape(root .. "/other"))
    assert.equals(vim.fs.normalize(project), Search.telescope_options("find").cwd)
    assert.equals(vim.fs.normalize(project .. "/src"), Search.telescope_options("grep").cwd)
    Settings.configure({ search = { find_root = "cwd" } })
    assert.equals(vim.fs.normalize(root .. "/other"), vim.fs.normalize(Search.root("find")))
  end)

  it("applies visibility in the real ripgrep file command", function()
    assert.equals(1, vim.fn.executable("rg"), "ripgrep is required")
    local project = root .. "/project"
    for _, dir in ipairs({ ".git", "node_modules", "my_node_modules", "vendor.git", "[vendor]" }) do
      vim.fn.mkdir(project .. "/" .. dir, "p")
      vim.fn.writefile({ "x" }, project .. "/" .. dir .. "/a.c")
    end
    vim.fn.writefile({ "ignored.c" }, project .. "/.gitignore")
    vim.fn.writefile({ "x" }, project .. "/ignored.c")
    vim.fn.writefile({ "x" }, project .. "/.hidden.c")
    Settings.configure({ search = { exclude_dirs = { ".git", "node_modules", "[vendor]" } } })
    local result = vim
      .system(Search.find_command(Search.visibility("telescope", "find")), {
        cwd = project,
        text = true,
      })
      :wait()
    assert.equals(0, result.code, result.stderr)
    local files = vim.split(result.stdout:gsub("\\", "/"), "\n", { trimempty = true })
    table.sort(files)
    assert.same({ ".gitignore", ".hidden.c", "my_node_modules/a.c", "vendor.git/a.c" }, files)
  end)

  it("keeps grep query option termination while exposing hidden and ignore policy", function()
    Settings.configure({
      search = { hidden = true, respect_gitignore = false, follow_links = true },
    })
    local grep = Search.telescope_options("grep")
    local args = grep.additional_args()
    assert.is_true(grep.hidden)
    assert.is_false(vim.tbl_contains(args, "--hidden"))
    assert.is_true(vim.tbl_contains(args, "--no-ignore"))
    local opts = Search.fzf_options("grep")
    assert.matches("%-%-follow", opts.rg_opts)
    assert.matches(" %-e$", opts.rg_opts)
  end)

  it("emits each visibility switch once at Telescope's actual job boundary", function()
    require("lazy").load({ plugins = { "telescope.nvim" } })
    local finders, pickers = require("telescope.finders"), require("telescope.pickers")
    local files = require("telescope.builtin.__files")
    local once, job, new = finders.new_oneshot_job, finders.new_job, pickers.new
    local commands = {}
    local function capture(argv)
      commands[#commands + 1] = argv
      return {}
    end
    finders.new_oneshot_job = capture
    finders.new_job = function(fn)
      return capture(fn("-needle"))
    end
    pickers.new = function()
      return { find = function() end }
    end
    local ok, err = pcall(function()
      Settings.configure({
        search = { hidden = true, respect_gitignore = false, follow_links = true },
      })
      files.find_files(Search.telescope_options("find"))
      files.live_grep(Search.telescope_options("grep"))
    end)
    finders.new_oneshot_job, finders.new_job, pickers.new = once, job, new
    assert.is_true(ok, err)
    assert.equals(2, #commands)
    for _, argv in ipairs(commands) do
      local counts = {}
      for _, token in ipairs(argv) do
        counts[token] = (counts[token] or 0) + 1
      end
      assert.equals(1, counts["--hidden"])
      assert.equals(1, counts["--no-ignore"])
      assert.equals(1, (counts["--follow"] or 0) + (counts["-L"] or 0))
    end
    local grep = commands[2]
    assert.equals("--", grep[#grep - 1])
    assert.equals("-needle", grep[#grep])
  end)

  it("passes literal exclusions and a dash-leading query through both grep backends", function()
    vim.fn.mkdir(".git", "p")
    vim.fn.writefile({ "ignored.txt" }, ".gitignore")
    for _, dir in ipairs({ "[vendor]", "build cache" }) do
      vim.fn.mkdir("src/" .. dir, "p")
      vim.fn.writefile({ "-needle excluded" }, "src/" .. dir .. "/hit.txt")
      vim.fn.writefile({ "-needle kept" }, dir)
    end
    vim.fn.writefile({ "-needle kept" }, "ignored.txt")
    vim.fn.writefile({ "-needle hidden" }, ".hidden.txt")
    Settings.configure({
      search = {
        hidden = false,
        respect_gitignore = false,
        exclude_dirs = { "[vendor]", "build cache" },
      },
    })

    local grep = Search.telescope_options("grep")
    assert.is_function(grep.additional_args)
    local argv = vim.list_extend({ "rg", "--files-with-matches" }, grep.additional_args())
    vim.list_extend(argv, { "--", "-needle", "." })
    local result = vim.system(argv, { text = true }):wait()
    assert.equals(0, result.code, result.stderr)
    local files =
      vim.split(result.stdout:gsub("\\", "/"):gsub("\r", ""), "\n", { trimempty = true })
    table.sort(files)
    assert.same({ "./[vendor]", "./build cache", "./ignored.txt" }, files)

    local opts = Search.fzf_options("grep")
    assert.is_string(opts.rg_opts)
    assert.matches(" %-e$", opts.rg_opts)
    local rows = vim.fn.systemlist("rg " .. opts.rg_opts .. " -needle .")
    assert.equals(0, vim.v.shell_error, vim.inspect(rows))
    local matches = {}
    for _, row in ipairs(rows) do
      local plain = row:gsub("\27%[[0-9;]*m", ""):gsub("\\", "/")
      matches[#matches + 1] = assert(plain:match("^(.-):1:1:%-needle kept$"), plain)
    end
    table.sort(matches)
    assert.same(files, matches)
  end)

  it("keeps same-named files when fd excludes literal directories", function()
    local actual_executable = vim.fn.executable
    local finder = actual_executable("fd") == 1 and "fd" or "fdfind"
    if actual_executable(finder) ~= 1 then
      pending("fd or fdfind is required for this backend check")
      return
    end
    local project = root .. "/project"
    vim.fn.mkdir(project .. "/nested/node_modules", "p")
    vim.fn.writefile({ "x" }, project .. "/nested/node_modules/a.c")
    vim.fn.writefile({ "x" }, project .. "/node_modules")
    Settings.configure({ search = { exclude_dirs = { "node_modules" } } })
    vim.fn.executable = function(name)
      return name == "rg" and 0 or actual_executable(name)
    end
    local ok, command = pcall(Search.find_command, Search.visibility("telescope", "find"))
    vim.fn.executable = actual_executable
    assert.is_true(ok, command)
    assert.equals(finder, command[1])
    local result = vim.system(command, { cwd = project, text = true }):wait()
    assert.equals(0, result.code, result.stderr)
    assert.equals("node_modules", result.stdout:gsub("[\r\n]+$", ""))
  end)

  it("refuses non-current replacement roots instead of silently changing cwd", function()
    local messages = {}
    vim.notify = function(message)
      messages[#messages + 1] = message
    end
    Settings.configure({ search = { replace_root = root .. "/other" } })
    assert.is_nil(Search.replace_options())
    assert.matches("cannot preserve a different root", messages[1])
    Settings.configure({ search = { replace_root = "cwd" } })
    assert.same({ prefills = { search = "needle" } }, Search.replace_options({ search = "needle" }))
  end)

  it("leaves the selector alone for native or disabled ownership", function()
    local spec = dofile(previous .. "/lua/plugins/finder.lua")[2]
    for _, provider in ipairs({ "native", false }) do
      Settings.configure({ selector = { provider = provider } })
      spec.init()
      assert.equals(old_select, vim.ui.select)
    end
  end)

  it("clears directory-open hooks when explorer automation is disabled", function()
    Settings.configure({ explorer = { auto_open = false } })
    local spec = dofile(previous .. "/lua/plugins/explorer.lua")
    spec.init()
    assert.same({}, vim.api.nvim_get_autocmds({ group = "user_neotree_dir" }))
  end)

  it("disables invalid automatic session options and retains default suppression", function()
    local path = previous .. "/lua/plugins/session.lua"
    local defaults = dofile(path).opts
    assert.is_true(defaults.auto_save)
    assert.is_true(defaults.auto_restore)
    for _, value in ipairs({ '"false"', "null", "0" }) do
      local file = root .. "/local.json"
      vim.fn.writefile({
        ('{"sessions":{"auto_save":%s,"auto_restore":%s,"suppressed_dirs":%s}}'):format(
          value,
          value,
          value
        ),
      }, file)
      assert.is_true(Settings.load(file))
      local opts = dofile(path).opts
      assert.is_false(opts.auto_save)
      assert.is_false(opts.auto_restore)
      assert.same(defaults.suppressed_dirs, opts.suppressed_dirs)
    end
    for _, bad in ipairs({ { disabled = true }, { "/a", 1 }, { "" } }) do
      Settings.configure({ sessions = { suppressed_dirs = bad } })
      assert.same(defaults.suppressed_dirs, dofile(path).opts.suppressed_dirs)
    end
  end)

  it(
    "matches suppression roots, including a leading environment variable and symlink globs",
    function()
      local project = assert(vim.uv.fs_realpath(root .. "/project"))
      local matches = require("auto-session.lib").find_matching_directory
      local function directories(paths)
        Settings.configure({ sessions = { suppressed_dirs = paths } })
        return dofile(previous .. "/lua/plugins/session.lua").opts.suppressed_dirs
      end
      local env = vim.env.NVIM_TEST_SUPPRESSED_ROOT
      vim.env.NVIM_TEST_SUPPRESSED_ROOT = root .. "/project"
      local dirs = directories({ "$NVIM_TEST_SUPPRESSED_ROOT/**" })
      local suppressed = matches(project .. "/src", dirs)
      vim.env.NVIM_TEST_SUPPRESSED_ROOT = env
      assert.is_true(suppressed)
      assert.is_false(matches(project .. "/src", directories({})))
      assert.is_false(matches(project .. "/src/deeper", directories({ "src" })))
      assert.is_true(matches(project .. "/src", directories({ "src" })))
      assert.is_true(matches(project .. "/a #+%", directories({ "a #+%" })))
      if vim.fn.has("win32") == 0 then
        local alias = root .. "/alias"
        assert(vim.uv.fs_symlink(project, alias))
        assert.is_true(matches(project .. "/src/deeper", directories({ alias .. "/**" })))
        local literal = root .. "/alias[1]"
        assert(vim.uv.fs_symlink(project, literal))
        assert.is_true(matches(project, directories({ literal })))
      end
    end
  )

  it("supports manual sessions, empty suppression and independent save thresholds", function()
    Settings.configure({
      sessions = {
        auto_save = false,
        auto_restore = false,
        suppressed_dirs = {},
        min_tabs = false,
        min_files = 1,
      },
    })
    local opts = dofile(previous .. "/lua/plugins/session.lua").opts
    assert.is_false(opts.auto_save)
    assert.is_false(opts.auto_restore)
    assert.same({}, opts.suppressed_dirs)
    vim.cmd.edit(vim.fn.fnameescape(root .. "/project/a.c"))
    assert.is_true(opts.args_allow_files_auto_save())
    Settings.configure({ sessions = { min_files = false } })
    assert.is_false(opts.args_allow_files_auto_save())
  end)

  it("makes scope serialization and restoration no-ops for global buffers", function()
    Settings.configure({ sessions = { global_buffers = true } })
    local opts = dofile(previous .. "/lua/plugins/session.lua").opts
    vim.g.ScopeState = "old tab map"
    opts.pre_save_cmds[3]()
    assert.is_nil(vim.g.ScopeState)
    vim.g.ScopeState = "a session from tab-scoped mode"
    opts.post_restore_cmds[1]()
    opts.post_restore_cmds[2]()
    assert.equals("a session from tab-scoped mode", vim.g.ScopeState)
    vim.g.ScopeState = nil
  end)

  it("exposes automatic suppression hooks with explicit context", function()
    local contexts = {}
    Settings.configure({
      sessions = {
        suppress = function(ctx)
          contexts[#contexts + 1] = ctx
          return true
        end,
      },
    })
    local opts = dofile(previous .. "/lua/plugins/session.lua").opts
    assert.is_false(opts.pre_restore_cmds[1]("sample"))
    assert.is_true(require("config.session").suppressed("sample"))
    assert.equals("sample", contexts[1].session_name)
    assert.equals(vim.fn.getcwd(), contexts[1].cwd)
  end)

  it("vetoes automatic saves before cleanup and preserves manual save calls", function()
    local policy = require("config.session")
    local calls = 0
    local original = function(name, opts)
      calls = calls + 1
      assert.equals("sample", name)
      return opts.is_autosave ~= true
    end
    local session = { save_session = original }
    Settings.configure({
      sessions = {
        suppress = function()
          return true
        end,
      },
    })
    assert.is_true(policy.attach(session))
    local wrapper = session.save_session
    assert.is_true(policy.attach(session))
    assert.equals(wrapper, session.save_session)
    assert.is_false(session.save_session("sample", { is_autosave = true }))
    assert.equals(0, calls)
    assert.is_true(session.save_session("sample", {}))
    assert.equals(1, calls)
    policy.detach(session)
    assert.equals(original, session.save_session)
  end)

  it("leaves later user save overrides intact when detaching the policy", function()
    local policy = require("config.session")
    local session = { save_session = function() end }
    policy.attach(session)
    local custom = function()
      return "custom"
    end
    session.save_session = custom
    policy.detach(session)
    assert.equals(custom, session.save_session)
  end)

  it("keeps manual scope serialization safe when automatic saves are suppressed", function()
    Settings.configure({
      sessions = {
        suppress = function()
          return true
        end,
      },
    })
    local opts = dofile(previous .. "/lua/plugins/session.lua").opts
    vim.g.ScopeState = nil
    opts.pre_save_cmds[3]()
    assert.equals("table", type(vim.json.decode(vim.g.ScopeState)))
    vim.g.ScopeState = nil
  end)
end)
