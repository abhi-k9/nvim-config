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
    -- Exercise the standalone revision probe too. Its caller may still need
    -- this index after verification, including when a dirty plugin is found.
    local index = dir .. "/empty-index"
    local previous = vim.env.GIT_INDEX_FILE
    vim.env.GIT_INDEX_FILE = index
    local ok, result = pcall(check, lock, dir)
    local inherited = vim.env.GIT_INDEX_FILE
    vim.env.GIT_INDEX_FILE = previous
    assert.is_true(ok, tostring(result))
    assert.same({}, result)
    assert.equals(index, inherited)
    assert.is_nil(vim.uv.fs_stat(index))
    vim.fn.writefile({ "local build output" }, plugin .. "/untracked")
    assert.same({}, check(lock, dir))
    vim.fn.writefile({ "-- local edit" }, plugin .. "/init.lua")
    assert.matches("tracked changes", check(lock, dir)[1])
    git("add", "init.lua")
    assert.matches("tracked changes", check(lock, dir)[1])
  end)

  it(
    "keeps repository config writes out of a calling editor and restores its environment",
    function()
      local create = dofile("tests/fixtures/git_review_repo.lua")
      local path, previous = dir .. "/caller-config", vim.env.GIT_CONFIG
      vim.fn.writefile({ "[user]", "  name = Caller" }, path)
      vim.env.GIT_CONFIG = path
      local ok, fixture = pcall(create)
      if ok then fixture.restore_environment() end
      local restored = vim.env.GIT_CONFIG
      vim.env.GIT_CONFIG = previous
      assert.is_true(ok, tostring(fixture))
      assert.equals(path, restored)
      assert.same({ "[user]", "  name = Caller" }, vim.fn.readfile(path))
      assert.equals("Review", fixture.git("config", "--local", "user.name"))
    end
  )

  it("restores the review fixture environment when setup fails before returning", function()
    local create = dofile("tests/fixtures/git_review_repo.lua")
    local system, previous, repo = vim.system, vim.env.REVIEW_TEST
    vim.env.REVIEW_TEST = "caller"
    vim.system = function(command)
      repo = command[3]
      error("injected git init error")
    end
    local ok, err = pcall(create)
    local restored = vim.env.REVIEW_TEST
    vim.system, vim.env.REVIEW_TEST = system, previous
    assert.is_false(ok)
    assert.matches("injected git init error", tostring(err))
    assert.equals("caller", restored)
    assert.is_nil(vim.uv.fs_stat(repo))
  end)

  it("refuses malformed pins before inspecting or installing cached plugins", function()
    local check = dofile("tests/plugin_revisions.lua")
    local lock = dir .. "/lock.json"
    vim.fn.mkdir(dir .. "/fixture")
    local file = assert(io.open(lock, "wb"))
    file:write('{\0"missing":{"commit":"' .. string.rep("a", 40) .. '"}}')
    file:close()
    local function rejected()
      local ok, err = pcall(check, lock, dir)
      assert.is_false(ok)
      assert.matches("invalid plugin pin", err)
    end
    rejected()
    for _, pins in ipairs({
      { fixture = {} },
      { missing = { commit = "main" } },
      { ["../sibling"] = { commit = string.rep("a", 40) } },
    }) do
      vim.fn.writefile({ vim.json.encode(pins) }, lock)
      rejected()
    end
  end)

  it("bounds Git concurrency and drains all checks even after failures", function()
    local check = dofile("tests/plugin_revisions.lua")
    local old, new = string.rep("a", 40), string.rep("b", 40)
    local lock, pins = dir .. "/lock.json", { absent = { commit = new } }
    for i = 1, 10 do
      vim.fn.mkdir(dir .. "/plugin" .. i .. "/.git", "p")
      pins["plugin" .. i] = { commit = new }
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
            signal = name == "plugin6" and 9 or 0,
            stdout = "# branch.oid " .. (name == "plugin2" and old or new) .. "\n",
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
      "plugin2: expected " .. new .. ", found " .. old,
      "plugin4: expected " .. new .. ", found invalid checkout",
      "plugin6: expected " .. new .. ", found invalid checkout",
      "plugin9: expected " .. new .. ", found invalid checkout",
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

  local plenary = vim.api.nvim_get_runtime_file("lua/plenary/busted.lua", false)[1]
  local plugin = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(assert(plenary))))
  local add_plenary = ("vim.opt.runtimepath:append(%q)"):format(plugin)

  it("fails a single spec that quits without publishing its results", function()
    vim.fn.writefile({ 'vim.cmd("qa!")' }, dir .. "/tests/example_spec.lua")
    local result = run({ add_plenary }, "tests/example_spec.lua")
    assert.equals(1, result.code)
    assert.matches("No test results", result.stderr)
  end)

  it("keeps child home writes inside the lifetime of the runner", function()
    vim.fn.writefile({
      "assert(vim.env.HOME == vim.env.USERPROFILE)",
      'assert(vim.fn.writefile({}, vim.env.HOME .. "/marker") == 0)',
      'vim.fn.writefile({vim.env.HOME}, "child-home")',
    }, dir .. "/tests/example_spec.lua")
    local result = run({ add_plenary }, "tests/example_spec.lua", { HOME = dir, USERPROFILE = dir })
    assert.equals(0, result.code, result.stderr)
    local child = vim.fn.readfile(dir .. "/child-home")[1]
    assert.is_not.equals(dir, child)
    assert.is_nil(vim.uv.fs_stat(child))
    assert.is_nil(vim.uv.fs_stat(dir .. "/marker"))
  end)

  it("isolates both runner processes from Git hooks without losing transport settings", function()
    local caller = dir .. "/caller"
    local git = caller .. "/.git"
    assert.equals(0, vim.system({ "git", "init", "-q", caller }):wait().code)
    local env = {
      GIT_DIR = git,
      GIT_WORK_TREE = caller,
      GIT_INDEX_FILE = git .. "/alternate",
      GIT_COMMON_DIR = git,
      GIT_CONFIG = git .. "/config",
      GIT_OBJECT_DIRECTORY = git .. "/objects",
      GIT_ALTERNATE_OBJECT_DIRECTORIES = git .. "/objects",
      GIT_QUARANTINE_PATH = git .. "/objects",
      GIT_IMPLICIT_WORK_TREE = "1",
      GIT_PREFIX = "sub/",
      GIT_GRAFT_FILE = git .. "/grafts",
      GIT_SHALLOW_FILE = git .. "/shallow",
      GIT_REPLACE_REF_BASE = "refs/other/",
      GIT_NAMESPACE = "caller",
    }
    local paths = vim.tbl_keys(env)
    local transport = {
      GIT_CONFIG_COUNT = "1",
      GIT_CONFIG_KEY_0 = "credential.helper",
      GIT_CONFIG_VALUE_0 = "fixture",
      GIT_ASKPASS = "fixture-askpass",
      GIT_SSH_COMMAND = "fixture-ssh",
      GIT_SSL_CAINFO = "fixture-ca",
      GIT_ALLOW_PROTOCOL = "file",
    }
    vim.fn.writefile({ 'io.stdout:write("clean child")' }, dir .. "/tests/example_spec.lua")
    local result = run({
      ("for _, key in ipairs(%s) do assert(not vim.env[key], key) end"):format(
        vim.inspect(paths, { newline = "", indent = "" })
      ),
      ("for key, value in pairs(%s) do assert(vim.env[key] == value, key) end"):format(
        vim.inspect(transport, { newline = "", indent = "" })
      ),
      add_plenary,
    }, "tests/example_spec.lua", vim.tbl_extend("error", env, transport))
    assert.equals(0, result.code, result.stderr)
    assert.matches("clean child", result.stdout)
  end)

  it("keeps the parent remote plugin manifest out of the child editor", function()
    local manifest = dir .. "/personal.vim"
    vim.fn.writefile({ "let g:parent_manifest = 1" }, manifest)
    vim.fn.writefile({
      'vim.cmd("runtime plugin/rplugin.vim")',
      'assert(vim.g.loaded_remote_plugins and not vim.g.parent_manifest, "foreign manifest")',
      "assert(not vim.env.VIMINIT and not vim.env.EXINIT)",
      'io.stdout:write("isolated child\\n")',
    }, dir .. "/tests/example_spec.lua")
    local result = run({ add_plenary }, "tests/example_spec.lua", {
      NVIM_RPLUGIN_MANIFEST = manifest,
      VIMINIT = "let g:caller = 1",
      EXINIT = "let g:caller = 1",
    })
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
      vim.fn.writefile({
        'describe("child", function() it("ran", function() vim.fn.writefile({}, "ran") end) end)',
      }, dir .. "/tests/example_spec.lua")
      local result = run({
        add_plenary,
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
