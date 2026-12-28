-- From the checkout root, pass a spec path for one file or omit it for
-- the full suite. Example in docs/development/contributing.md.
-- Run this file with nvim -l so a Lua error returns a failing exit status.
-- Each run gets its own config and state. Plugins stay in the test cache.
local checkout = vim.fn.getcwd()
local cache = vim.fn.stdpath("cache") .. "/config-tests"
local run = vim.fn.tempname()
vim.o.shadafile = "NONE"
local runner_dir = vim.fs.dirname(vim.fs.abspath(debug.getinfo(1, "S").source:sub(2)))
dofile(vim.fs.joinpath(runner_dir, "fixtures", "editor_environment.lua"))(vim.env)
vim.env.NVIM_APPNAME = "nvim"
vim.env.XDG_STATE_HOME = run .. "/state"
vim.env.XDG_CONFIG_HOME = run .. "/config"
vim.env.XDG_CONFIG_DIRS = run .. "/system-config"
vim.env.XDG_DATA_DIRS = run .. "/system-data"
vim.env.XDG_DATA_HOME = cache .. "/data"
vim.env.XDG_CACHE_HOME = cache .. "/cache"
vim.env.NVIM_LOG_FILE = run .. "/nvim.log"
assert(vim.fn.mkdir(run, "p") == 1)
-- The parent started before these environment changes. Discard its inherited
-- runtime search path too; Plenary children start with the isolated paths.
vim.opt.runtimepath = { vim.env.VIMRUNTIME }
vim.opt.packpath = { vim.env.VIMRUNTIME }

if vim.fn.filereadable(checkout .. "/lazy-lock.json") == 1 then
  local config = vim.fn.stdpath("config")
  vim.env.NVIM_TEST_CONFIG = config
  -- Test the files currently on disk, including local edits. Lazy can
  -- rewrite its private lockfile during installation without touching ours.
  local function copy(relative)
    local destination = config .. "/" .. relative
    vim.fn.mkdir(vim.fs.dirname(destination), "p")
    assert(vim.uv.fs_copyfile(checkout .. "/" .. relative, destination))
  end
  for _, file in ipairs({ "init.lua", "lazy-lock.json", "README.md", "CHANGES.md" }) do
    copy(file)
  end
  for _, tree in ipairs({ "lua", "doc", "docs" }) do
    for name, kind in vim.fs.dir(checkout .. "/" .. tree, { depth = math.huge }) do
      if kind == "file" then copy(tree .. "/" .. name) end
    end
  end
end

local child_init = vim.fs.joinpath(runner_dir, "child_init.lua")
local target = arg[1] or "tests/"
local stat = vim.uv.fs_stat(target)
assert(stat, "test target does not exist: " .. target)
if stat.type == "directory" then
  assert(
    vim.fs.find(function(name)
      return name:match("_spec%.lua$") ~= nil
    end, { path = target, type = "file" })[1],
    "no specs in " .. target
  )
else
  assert(stat.type == "file" and target:match("_spec%.lua$"), "expected a *_spec.lua file")
end

local lock = checkout .. "/lazy-lock.json"
local plugins = vim.fn.stdpath("data") .. "/lazy"
local function check_plugins()
  if vim.fn.filereadable(lock) == 0 then return end -- Standalone runner fixtures.
  local errors, missing = dofile(checkout .. "/tests/plugin_revisions.lua")(lock, plugins)
  assert(
    #errors == 0,
    ("Stale test cache. Stop test runs, move %s aside and retry.\n%s"):format(
      plugins,
      table.concat(errors, "\n")
    )
  )
  return missing
end

local installing = check_plugins()
assert(not installing or vim.env.NVIM_OFFLINE ~= "1", "Incomplete offline test cache: " .. cache)
-- Embedded editors may start in a fixture directory. Pass the same init
-- used by the parent, including when the runner itself is under test.
vim.env.NVIM_TEST_INIT = checkout .. "/tests/minimal_init.lua"
dofile(vim.env.NVIM_TEST_INIT)
-- Missing plugins are expected on first boot. Check the resulting revisions
-- before handing any specs to Plenary, including single-file invocations.
if installing then assert(not check_plugins(), "Test plugin installation incomplete") end

-- Lazy generates tags on install. A manually populated, revision-clean
-- test cache may have skipped that step. Keep help on the real plugin's
-- runtimepath so a failure to load its provider still fails the spec.
local function prepare_help(plugin)
  local doc = plugin .. "/doc"
  local directory = vim.uv.fs_lstat(doc)
  if not directory or directory.type ~= "directory" or vim.uv.fs_lstat(doc .. "/tags") then
    return
  end
  -- Build beside the test cache, then publish without replacing another
  -- runner's index. Never truncate an existing file or follow a tags link.
  local stage = assert(vim.uv.fs_mkdtemp(cache .. "/help-XXXXXX"))
  local ok, err = xpcall(function()
    local found = false
    for name, kind in vim.fs.dir(doc) do
      if kind == "file" and name:match("%.txt$") then
        assert(vim.uv.fs_copyfile(doc .. "/" .. name, stage .. "/" .. name))
        found = true
      end
    end
    if not found then return end
    vim.api.nvim_cmd({ cmd = "helptags", args = { stage }, magic = { file = false } }, {})
    local linked, message, code = vim.uv.fs_link(stage .. "/tags", doc .. "/tags")
    assert(linked or code == "EEXIST", message)
  end, debug.traceback)
  vim.fn.delete(stage, "rf")
  assert(ok, err)
end
if vim.fn.filereadable(lock) == 1 then
  for name in pairs(vim.json.decode(table.concat(vim.fn.readfile(lock), "\n"))) do
    local plugin = plugins .. "/" .. name
    if vim.uv.fs_lstat(plugin).type == "directory" then prepare_help(plugin) end
  end
end

-- The installing editor may need the user's Git and SSH configuration.
-- Give spec processes a disposable home only after installation finishes.
local home = run .. "/home"
assert(vim.fn.mkdir(home) == 1)
vim.env.HOME, vim.env.USERPROFILE = home, home

-- Keep the child's exit signal and diagnostics for a single spec. As in
-- Plenary's directory runner, a clean exit alone cannot prove completion.
if stat.type == "file" then
  local report = run .. "/result.json"
  local result = vim
    .system({
      vim.v.progpath,
      "--headless",
      "--noplugin",
      "-i",
      "NONE",
      "-u",
      child_init,
      "-c",
      ('lua require("plenary.busted").run(vim.env.NVIM_TEST_SPEC, { check_init = true, report = %q })'):format(
        report
      ),
    }, { env = { NVIM_TEST_SPEC = vim.fn.fnamemodify(target, ":p") }, text = true })
    :wait(60000)
  io.stdout:write(result.stdout or "")
  io.stderr:write(result.stderr or "")
  if result.code == 124 then
    io.stderr:write(("tests: %s timed out after 60 seconds\n"):format(target))
  elseif result.signal ~= 0 then
    io.stderr:write(("tests: %s terminated by signal %d\n"):format(target, result.signal))
  elseif result.code == 0 then
    assert(vim.fn.filereadable(report) == 1, "No test results from " .. target)
    local results = vim.json.decode(table.concat(vim.fn.readfile(report), "\n"))
    for _, key in ipairs({ "pass", "fail", "pending", "errs" }) do
      assert(vim.islist(results[key]), "Invalid test results from " .. target)
    end
    assert(#results.fail + #results.errs == 0, "Failed test results from " .. target)
  end
  vim.cmd(("cquit %d"):format((result.code ~= 0 or result.signal ~= 0) and 1 or 0))
  return
end
require("plenary.test_harness").test_directory(target, {
  minimal_init = child_init,
  -- Sequential children avoid shared-cache contention and UI timer starvation.
  sequential = true,
  timeout = 60000,
})
