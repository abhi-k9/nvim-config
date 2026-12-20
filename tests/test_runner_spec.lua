local runner = vim.fn.getcwd() .. "/tests/run.lua"

describe("headless test runner failures", function()
  local dir
  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir .. "/tests", "p")
    vim.fn.writefile({}, dir .. "/tests/example_spec.lua")
  end)
  after_each(function()
    vim.fn.delete(dir, "rf")
  end)

  it("distinguishes a fresh cache from an outdated or broken checkout", function()
    local check = dofile("tests/plugin_revisions.lua")
    local lock = dir .. "/lock.json"
    local function pin(sha)
      vim.fn.writefile({ vim.json.encode({ fixture = { commit = sha } }) }, lock)
    end
    pin(string.rep("a", 40))
    local errors, missing = check(lock, dir)
    assert.is_true(missing)
    assert.same({}, errors)
    local plugin = dir .. "/fixture"
    vim.fn.mkdir(plugin)
    assert.matches("invalid checkout", check(lock, dir)[1])
    local function git(...)
      local result = vim.system({ "git", "-C", plugin, ... }):wait()
      assert.equals(0, result.code, result.stderr)
      return vim.trim(result.stdout)
    end
    git("init", "-q")
    vim.fn.writefile({ "-- fixture" }, plugin .. "/init.lua")
    git("add", "init.lua")
    git(
      "-c",
      "user.name=Fixture",
      "-c",
      "user.email=fixture@example.com",
      "-c",
      "commit.gpgsign=false",
      "commit",
      "--allow-empty",
      "-m",
      "fixture"
    )
    assert.matches("fixture: expected", check(lock, dir)[1])
    pin(git("rev-parse", "HEAD"))
    errors, missing = check(lock, dir)
    assert.is_false(missing)
    assert.same({}, errors)
    vim.fn.writefile({ "local build output" }, plugin .. "/untracked")
    assert.same({}, check(lock, dir))
    vim.fn.writefile({ "-- local edit" }, plugin .. "/init.lua")
    assert.matches("tracked changes", check(lock, dir)[1])
    git("add", "init.lua")
    assert.matches("tracked changes", check(lock, dir)[1])
  end)

  it("bounds Git concurrency and drains all checks even after failures", function()
    local check = dofile("tests/plugin_revisions.lua")
    local lock, pins = dir .. "/lock.json", { absent = { commit = "new" } }
    for i = 1, 10 do
      vim.fn.mkdir(dir .. "/plugin" .. i .. "/.git", "p")
      pins["plugin" .. i] = { commit = "new" }
    end
    vim.fn.writefile({ vim.json.encode(pins) }, lock)
    local system, live, peak, done = vim.system, 0, 0, 0
    vim.system = function(cmd)
      local name = vim.fs.basename(cmd[3])
      if name == "plugin9" then error("spawn failed") end
      live = live + 1
      peak = math.max(peak, live)
      return {
        wait = function()
          done, live = done + 1, live - 1
          if name == "plugin4" then return { code = 1 } end
          return {
            code = 0,
            stdout = "# branch.oid " .. (name == "plugin2" and "old" or "new") .. "\n",
          }
        end,
      }
    end
    local ok, errors, missing = pcall(check, lock, dir)
    vim.system = system
    assert.is_true(ok, tostring(errors))
    assert.same({ 4, 9, 0 }, { peak, done, live })
    assert.is_true(missing)
    assert.same({
      "plugin2: expected new, found old",
      "plugin4: expected new, found invalid checkout",
      "plugin9: expected new, found invalid checkout",
    }, errors)
  end)

  local function run(init, target, env)
    vim.fn.writefile(init, dir .. "/tests/minimal_init.lua")
    local command = { vim.v.progpath, "--headless", "--noplugin", "-u", "NONE", "-l", runner }
    if target then command[#command + 1] = target end
    local result = vim.system(command, { cwd = dir, text = true, env = env }):wait(15000)
    assert.equals(0, result.signal, result.stderr)
    return result
  end

  it("keeps the parent remote plugin manifest out of the child editor", function()
    local manifest = dir .. "/personal.vim"
    vim.fn.writefile({ "let g:parent_manifest = 1" }, manifest)
    local result = run(
      {
        'package.preload["plenary.busted"] = function() return { run = function()',
        'vim.cmd("runtime plugin/rplugin.vim")',
        "if not vim.g.loaded_remote_plugins or vim.g.parent_manifest then",
        '  io.stderr:write("foreign manifest")',
        '  vim.cmd("cquit 1")',
        "end",
        'if vim.env.VIMINIT or vim.env.EXINIT then vim.cmd("cquit 1") end',
        'io.stdout:write("isolated child\\n")',
        'vim.cmd("qa!")',
        "end } end",
      },
      "tests/example_spec.lua",
      {
        NVIM_RPLUGIN_MANIFEST = manifest,
        VIMINIT = "let g:caller = 1",
        EXINIT = "let g:caller = 1",
      }
    )
    assert.equals(0, result.code, result.stderr)
    assert.matches("isolated child", result.stdout)
  end)

  it("exits promptly when the test initialization fails", function()
    local result = run({ 'error("injected init failure")' })
    assert.equals(1, result.code, result.stderr)
    assert.matches("injected init failure", result.stderr)
  end)

  for _, target in ipairs({ "tests/example_spec.lua", "tests/" }) do
    it("stops before running specs on child init failure for " .. target, function()
      local plenary = vim.api.nvim_get_runtime_file("lua/plenary/busted.lua", false)[1]
      local plugin = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(assert(plenary))))
      vim.fn.writefile({
        'describe("child", function() it("ran", function() vim.fn.writefile({}, "ran") end) end)',
      }, dir .. "/tests/example_spec.lua")
      local result = run({
        ("vim.opt.runtimepath:append(%q)"):format(plugin),
        'if vim.env.FIXTURE_PARENT_READY then error("child-only init failure") end',
        'vim.env.FIXTURE_PARENT_READY = "1"',
      }, target)
      local output = result.stdout .. result.stderr
      assert.equals(1, result.code, output)
      assert.matches("child%-only init failure", output)
      assert.equals(0, vim.fn.filereadable(dir .. "/ran"))
    end)
  end

  it("exits promptly when starting the test harness fails", function()
    local result = run({
      'package.preload["plenary.test_harness"] = function() error("injected harness failure") end',
    })
    assert.equals(1, result.code, result.stderr)
    assert.matches("injected harness failure", result.stderr)
  end)

  it("rejects missing targets and directories without specs", function()
    vim.fn.mkdir(dir .. "/empty", "p")
    for _, target in ipairs({ "missing", "empty" }) do
      local result = run({}, target)
      assert.equals(1, result.code)
      assert.is_truthy(result.stderr:find(target, 1, true))
    end
  end)

  it("runs a selected file with the child initializer and propagates failure", function()
    local target = "tests/selected % spec_spec.lua"
    vim.fn.writefile({}, dir .. "/" .. target)
    local result = run({
      'package.preload["plenary.busted"] = function() return { run = function(path)',
      'assert(vim.fs.basename(path) == "selected % spec_spec.lua")',
      'io.stderr:write("selected fixture failed\\n")',
      'vim.cmd("cquit 1")',
      "end } end",
    }, target)
    assert.equals(1, result.code)
    assert.matches("selected fixture failed", result.stderr)
  end)

  local posix_it = vim.fn.has("win32") == 0 and it or pending
  posix_it("reports a child terminated by a POSIX signal as a failed spec", function()
    local result = run({
      'package.preload["plenary.busted"] = function() return { run = function()',
      "assert(vim.uv.kill(vim.fn.getpid(), 9))",
      "end } end",
    }, "tests/example_spec.lua")
    assert.equals(1, result.code)
    assert.matches("example_spec.lua terminated by signal 9", result.stderr)
  end)

  it("forwards a test directory as data and selects the cwd's initializer", function()
    vim.fn.mkdir(dir .. "/specs with spaces", "p")
    vim.fn.writefile({}, dir .. "/specs with spaces/example_spec.lua")
    local result = run({
      'package.preload["plenary.test_harness"] = function() return { test_directory = function(target, opts)',
      'assert(target == "specs with spaces")',
      'assert(vim.fs.basename(opts.minimal_init) == "child_init.lua")',
      "assert(opts.sequential == true)",
      'assert(vim.fs.normalize(vim.fn.stdpath("data")):find("/config-tests/data/", 1, true))',
      'io.stdout:write("correct runner target\\n")',
      "end } end",
    }, "specs with spaces")
    assert.equals(0, result.code, result.stderr)
    assert.matches("correct runner target", result.stdout)
  end)
end)
