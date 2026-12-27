local drain = dofile("tests/fixtures/drain.lua")
local api = vim.api
local function cd(dir)
  vim.cmd.cd(vim.fn.fnameescape(dir))
end

describe("external C/C++ policies", function()
  local base, root, other, style, tidy, build, file, cwd, buf
  local system, executable, jobs, restore_snapshot

  before_each(function()
    system, executable, jobs = vim.system, vim.fn.executable, {}
    cwd = vim.fn.getcwd(-1, -1)
    base = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(base, "p")
    base = vim.fs.normalize(vim.uv.fs_realpath(base))
    root, other = base .. "/app", base .. "/app2"
    style, tidy = base .. "/shared style.yaml", base .. "/shared tidy.yaml"
    build, file = base .. "/release build", root .. "/test file.cpp"
    for _, dir in ipairs({ root, other, build }) do
      vim.fn.mkdir(dir)
    end
    vim.fn.writefile({ "BasedOnStyle: LLVM", "IndentWidth: 5" }, style)
    vim.fn.writefile({ "Checks: '-*,modernize-use-nullptr'" }, tidy)
    vim.fn.writefile({ "int *p = 0;" }, file)
    vim.fn.writefile({ "[]" }, build .. "/compile_commands.json")
    cd(root)
    vim.cmd.tabnew()
    vim.cmd("noautocmd edit " .. vim.fn.fnameescape(file))
    vim.cmd("noautocmd setlocal filetype=cpp")
    buf = api.nvim_get_current_buf()
  end)

  after_each(function()
    if restore_snapshot then
      restore_snapshot()
      restore_snapshot = nil
    end
    vim.system, vim.fn.executable = system, executable
    vim.cmd("tabclose!")
    if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    cd(cwd)
    vim.fn.delete(base, "rf")
  end)

  local function rejects(command, reason)
    local notify, message = vim.notify
    vim.notify = function(text, level)
      if level == vim.log.levels.ERROR then message = text end
    end
    local ok, err = pcall(vim.cmd, command)
    vim.notify = notify
    assert(ok, err)
    assert.is_truthy(message and message:find(reason, 1, true), message or "Expected " .. reason)
  end

  local function args(range)
    local config = require("conform").get_formatter_config("clang_format", buf)
    local ctx = { buf = buf, filename = file, range = range }
    return (range and config.range_args or config.args)(config, ctx)
  end

  it(
    "selects independently, persists across reloads and scopes Conform to the active project",
    function()
      local original = { "-assume-filename", "$FILENAME" }
      assert.same(original, args())
      vim.cmd("ClangFormatFile ../shared style.yaml")
      vim.cmd("ClangTidyFile " .. vim.fn.fnameescape(tidy))
      package.loaded["config.clang_policy"] = nil
      vim.cmd.ScoperReload()
      assert.equals("--style=file:" .. style, args()[1])
      local range = args({ start = { 1, 0 }, ["end"] = { 1, 5 } })
      assert.equals("--style=file:" .. style, range[1])
      assert.is_true(vim.tbl_contains(range, "--offset"))
      local info = require("config.format_info")
      assert.is_truthy(table.concat(info.lines(info.snapshot(buf)), "\n"):find(style, 1, true))
      cd(other)
      assert.same(original, args())
      vim.cmd("ClangFormatFile " .. vim.fn.fnameescape(style))
      assert.same(original, args())
      vim.cmd("ClangFormatFile!")
      cd(root)
      assert.equals("--style=file:" .. style, args()[1])
      vim.cmd("ClangFormatFile!")
      assert.same(original, args())
      local policy = require("config.clang_policy")
      assert.equals(tidy, policy.selected(root, "tidy"))
      vim.cmd("ClangTidyFile!")
      assert.is_nil(policy.selected(root, "tidy"))
      assert.same({ "test file.cpp" }, vim.fn.readdir(root))
    end
  )

  it(
    "rejects bad replacements and refuses to silently use another style when the file disappears",
    function()
      vim.cmd("ClangFormatFile " .. vim.fn.fnameescape(style))
      rejects("ClangFormatFile .", "readable file")
      rejects("ClangFormatFile! another", "without a path")
      assert.equals("--style=file:" .. style, args()[1])
      vim.fn.delete(style)
      assert.has_error(function()
        args()
      end)
      vim.cmd("ClangFormatFile!")
      assert.equals("-assume-filename", args()[1])
    end
  )

  it("accepts a new file only under a resolved project and an existing parent", function()
    local contains = require("config.clang_policy").contains
    assert.is_true(contains(root, root .. "/new.cpp"))
    assert.is_false(contains(root, root .. "/missing/new.cpp"))
    assert.is_false(contains(root, other .. "/new.cpp"))
    if vim.fn.has("win32") == 0 then
      -- Normalizing before checking existence would invent the missing directory.
      assert.is_false(contains(root .. "/missing/..", file))
    end
  end)

  it("does not apply an external style to an unresolved symlink", function()
    local link = root .. "/alias.cpp"
    local target = other .. "/later.cpp"
    local ok, err, code = vim.uv.fs_symlink(target, link)
    if vim.fn.has("win32") == 1 and code == "EPERM" then return end
    assert(ok, err)
    vim.cmd("ClangFormatFile " .. vim.fn.fnameescape(style))
    local policy = require("config.clang_policy")
    assert.is_nil(policy.style(link))
    vim.fn.writefile({ "int external;" }, target)
    assert.is_nil(policy.style(link))
    assert.equals(0, vim.fn.delete(link))
    assert.equals(style, policy.style(link))
    vim.cmd("ClangFormatFile!")
  end)

  local function mock_tidy()
    vim.fn.executable = function(name)
      if name == "clang-tidy" then return 1 end
      return executable(name)
    end
    vim.system = function(cmd, opts, callback)
      if cmd[1] ~= "clang-tidy" then return system(cmd, opts, callback) end
      local job = { cmd = cmd, opts = opts, finish = callback }
      function job:kill()
        self.killed = true
      end
      table.insert(jobs, job)
      return job
    end
  end

  local function finish(job)
    job.finish({
      code = 0,
      signal = 0,
      stdout = file .. ":1:10: warning: use nullptr [modernize-use-nullptr]\n",
    })
    drain()
  end

  it(
    "checks saved text against the selected original build and writes only the initiating location list",
    function()
      vim.cmd("ScoperDatabase " .. vim.fn.fnameescape(build .. "/compile_commands.json"))
      vim.cmd("ClangTidyFile ../shared tidy.yaml")
      mock_tidy()
      vim.cmd.ClangTidy()
      local job = jobs[1]
      assert.same({
        "clang-tidy",
        "--quiet",
        "--use-color=false",
        "--config-file=" .. tidy,
        "-p",
        build,
        api.nvim_buf_get_name(buf),
      }, job.cmd)
      assert.equals(root, vim.fs.normalize(job.opts.cwd))
      local win, quickfix = api.nvim_get_current_win(), vim.fn.getqflist()
      vim.cmd.split()
      local other_win = api.nvim_get_current_win()
      finish(job)
      local items = vim.fn.getloclist(win)
      assert.equals(1, #items)
      assert.equals(buf, items[1].bufnr)
      assert.equals(10, items[1].col)
      assert.equals("W", items[1].type)
      assert.equals(other_win, api.nvim_get_current_win())
      assert.same(quickfix, vim.fn.getqflist())
      vim.cmd("ClangTidyFile!")
      vim.cmd("ScoperDatabase!")
      vim.cmd.ClangTidy()
      assert.same(
        { "clang-tidy", "--quiet", "--use-color=false", api.nvim_buf_get_name(buf) },
        jobs[2].cmd
      )
      finish(jobs[2])
    end
  )

  it("leaves newer location lists and in-place updates alone", function()
    mock_tidy()
    local function list()
      return vim.fn.getloclist(0, { id = 0, title = 0, items = 0, changedtick = 0 })
    end
    for i, action in ipairs({ " ", "r" }) do
      vim.cmd.ClangTidy()
      vim.fn.setloclist(0, {}, action, {
        title = "newer list " .. i,
        items = { { bufnr = buf, lnum = 1, text = "keep me" } },
      })
      local expected = list()
      finish(jobs[i])
      assert.same(expected, list())
    end
  end)

  it("keeps forward history when browsing an earlier location list", function()
    mock_tidy()
    local function push(title)
      vim.fn.setloclist(0, {}, " ", {
        title = title,
        items = { { bufnr = buf, lnum = 1, text = title } },
      })
    end
    local function tail()
      return vim.fn.getloclist(0, { id = 0, nr = "$", title = 0 })
    end
    push("first")
    vim.cmd.ClangTidy()
    push("second")
    vim.cmd.lolder()
    local second = tail()
    finish(jobs[1])
    assert.same(second, tail())
    assert.equals("first", vim.fn.getloclist(0, { title = 0 }).title)
    vim.cmd.ClangTidy()
    finish(jobs[2])
    assert.matches("clang%-tidy", tail().title)
    vim.cmd.lolder()
    assert.equals("second", vim.fn.getloclist(0, { title = 0 }).title)
  end)

  it("reads the project and selected database from one snapshot per check", function()
    mock_tidy()
    local scoper, counts = require("scoper"), { state = 0, status = 0 }
    local snapshot, status = scoper.snapshot, scoper.status_snapshot
    restore_snapshot = function()
      scoper.snapshot, scoper.status_snapshot = snapshot, status
    end
    scoper.snapshot = function()
      counts.state = counts.state + 1
      return snapshot()
    end
    scoper.status_snapshot = function()
      counts.status = counts.status + 1
      return status()
    end
    vim.cmd.ClangTidy()
    finish(jobs[1])
    assert.same({ state = 0, status = 2 }, counts)
    assert.equals(1, #vim.fn.getloclist(0))
  end)

  it("rejects a stale build, a missing policy or an unavailable executable", function()
    mock_tidy()
    local db = build .. "/compile_commands.json"
    vim.cmd("ScoperDatabase " .. vim.fn.fnameescape(db))
    vim.cmd.ClangTidy()
    vim.fn.writefile({ "[ ]" }, db)
    finish(jobs[1])
    assert.same({}, vim.fn.getloclist(0))
    vim.cmd.ClangTidy()
    vim.cmd("ScoperDatabase!")
    finish(jobs[2])
    assert.same({}, vim.fn.getloclist(0))
    vim.cmd("ClangTidyFile ../shared tidy.yaml")
    vim.fn.delete(tidy)
    rejects("ClangTidy", "missing clang-tidy file")
    vim.cmd("ClangTidyFile!")
    vim.fn.executable = function()
      return 0
    end
    rejects("ClangTidy", "Install standalone clang-tidy")
    assert.equals(2, #jobs)
  end)

  it("discards superseded checks, project or policy changes and unsaved edits", function()
    mock_tidy()
    vim.cmd.ClangTidy()
    vim.cmd.ClangTidy()
    assert.is_true(jobs[1].killed)
    finish(jobs[1])
    vim.cmd("ClangTidyFile ../shared tidy.yaml")
    finish(jobs[2])
    vim.cmd.ClangTidy()
    cd(other)
    finish(jobs[3])
    rejects("ClangTidy", "outside the active project")
    cd(root)
    vim.cmd.ClangTidy()
    api.nvim_set_current_line("int *p = nullptr;")
    finish(jobs[4])
    rejects("ClangTidy", "Save the C/C++ file")
    assert.same({}, vim.fn.getloclist(0))
    assert.equals(4, #jobs)
  end)
end)
