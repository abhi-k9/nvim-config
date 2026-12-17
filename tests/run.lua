-- From the checkout root, pass a spec path for one file or omit it for
-- the full suite. Example in docs/development/contributing.md.
-- Run this file with nvim -l so a Lua error returns a failing exit status.
-- Each run gets its own config and state. Plugins stay in the test cache.
local checkout = vim.fn.getcwd()
local cache = vim.fn.stdpath("cache") .. "/config-tests"
local run = vim.fn.tempname()
vim.o.shadafile = "NONE"
vim.env.NVIM = nil
vim.env.SCOPER_STATE_DIR = nil
vim.env.SCOPER_EXECUTABLE = nil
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

local runner = debug.getinfo(1, "S").source:sub(2)
local child_init = vim.fs.joinpath(vim.fs.dirname(vim.fs.abspath(runner)), "child_init.lua")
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

local function check_plugins()
  local lock = checkout .. "/lazy-lock.json"
  if vim.fn.filereadable(lock) == 0 then return end -- Standalone runner fixtures.
  local plugins = vim.fn.stdpath("data") .. "/lazy"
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
-- Embedded editors may start in a fixture directory. Pass the same init
-- used by the parent, including when the runner itself is under test.
vim.env.NVIM_TEST_INIT = checkout .. "/tests/minimal_init.lua"
dofile(vim.env.NVIM_TEST_INIT)
-- Missing plugins are expected on first boot. Check the resulting revisions
-- before handing any specs to Plenary, including single-file invocations.
if installing then assert(not check_plugins(), "Test plugin installation incomplete") end
-- Plenary's Windows directory finder starts PowerShell with the target as
-- cwd. A single spec is a file, so invoke the same Busted entry point directly.
if stat.type == "file" then
  local result = vim
    .system({
      vim.v.progpath,
      "--headless",
      "--noplugin",
      "-u",
      child_init,
      "-c",
      'lua require("plenary.busted").run(vim.env.NVIM_TEST_SPEC)',
    }, { env = { NVIM_TEST_SPEC = vim.fn.fnamemodify(target, ":p") }, text = true })
    :wait(60000)
  io.stdout:write(result.stdout or "")
  io.stderr:write(result.stderr or "")
  if result.code == 124 then
    io.stderr:write(("tests: %s timed out after 60 seconds\n"):format(target))
  elseif result.signal ~= 0 then
    io.stderr:write(("tests: %s terminated by signal %d\n"):format(target, result.signal))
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
