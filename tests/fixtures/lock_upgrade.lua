-- Run as a separate editor after preparing the locked plugins. Never let
-- the fixture update the shared cache or contact an external Git remote.
dofile("tests/fixtures/editor_environment.lua")(vim.env)
local pinned = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
local root = vim.fn.tempname()
vim.env.GIT_ALLOW_PROTOCOL = "file"
vim.env.XDG_CONFIG_HOME = root .. "/config"
-- Keep the real pinned manager in a directory that would be split or
-- expanded by an unescaped runtimepath. No preloaded module may mask it.
vim.env.literal = nil
vim.env.XDG_DATA_HOME = root .. "/data [ab], α #% $literal"
vim.env.XDG_CACHE_HOME = root .. "/cache"
vim.env.XDG_STATE_HOME = root .. "/state"
vim.opt.runtimepath = { vim.env.VIMRUNTIME }
vim.opt.packpath = { vim.env.VIMRUNTIME }

local function git(...)
  local r = vim.system({ "git", ... }, { text = true }):wait()
  assert(r.code == 0 and r.signal == 0, r.stderr)
  return vim.trim(r.stdout)
end
local function head(dir)
  return git("-C", dir, "rev-parse", "HEAD")
end
local data = vim.fn.stdpath("data") .. "/lazy"
local manager = data .. "/lazy.nvim"
local config = vim.fn.stdpath("config")
local remote = vim.fs.normalize(config, { plain = true }) .. "/remote"
vim.fn.mkdir(config .. "/lua/plugins", "p")
vim.fn.mkdir(data, "p")
-- The manager may be detached in a shallow test cache. Give the private
-- clone a branch so Lazy can record its own revision.
git("clone", "--no-hardlinks", pinned, manager)
git("-C", manager, "checkout", "-B", "test-manager", head(pinned))
vim.fn.mkdir(config .. "/lua/config", "p")
for _, module in ipairs({ "lazy", "plugin_spec", "runtime_path" }) do
  local name = "/lua/config/" .. module .. ".lua"
  assert(vim.uv.fs_copyfile(vim.fn.getcwd() .. name, config .. name))
end
-- A local override must survive both the automatic installation reload
-- and a later cleanup with the pinned manager.
local work = data .. "/projects/my checkout"
vim.fn.writefile({
  ("return { plugin_specs = function() return { { dir = %q, name = 'local-alias' } } end }"):format(
    work
  ),
}, config .. "/lua/config/settings.lua")
git("init", "-b", "main", remote)
local function commit(text)
  git(
    "-C",
    remote,
    "-c",
    "user.name=Test",
    "-c",
    "user.email=test@example.org",
    "commit",
    "--no-gpg-sign",
    "--allow-empty",
    "-m",
    text
  )
  return head(remote)
end
local old = commit("old")
git("clone", remote, data .. "/present")
git("clone", remote, data .. "/unused")
git("clone", remote, work)
assert(vim.fn.writefile({ "staged" }, work .. "/tracked") == 0)
git("-C", work, "add", "tracked")
assert(vim.fn.writefile({ "working" }, work .. "/tracked") == 0)
assert(vim.fn.writefile({ "private" }, work .. "/untracked") == 0)
local new = commit("new")
-- Lazy identifies duplicate plugin specs by URL as well as name.
git("clone", "--bare", remote, remote .. ".git")
vim.fn.writefile({
  ("return { { url = %q, name = 'present' }, { url = %q, name = 'missing' } }"):format(
    remote,
    remote .. ".git"
  ),
}, config .. "/lua/plugins/test.lua")
local file = config .. "/lazy-lock.json"
local original = vim.json.encode({
  present = { branch = "main", commit = new },
  missing = { branch = "main", commit = old },
  ["lazy.nvim"] = { branch = "test-manager", commit = head(manager) },
})
vim.fn.writefile({ original }, file)
vim.go.loadplugins = true
vim.opt.runtimepath:prepend(config)
dofile(config .. "/lua/config/lazy.lua")
local function normalized(path)
  return vim.fs.normalize(path, { plain = true })
end
local source = debug.getinfo(require("lazy").setup, "S").source:sub(2)
assert(normalized(source) == normalized(manager .. "/lua/lazy/init.lua"), source)
assert(head(data .. "/present") == old, "startup updated an existing checkout")
assert(head(data .. "/missing") == old, "install ignored its pin")
assert(vim.fn.readfile(file)[1] == original, "startup rewrote the lock")
-- Inspect the incoming commit before restoring. Keep the shipped checker
-- default and the original plugin spec outside this disposable editor.
local lazy = require("lazy")
local config_state = require("lazy.core.config")
local present = config_state.plugins.present
assert(not config_state.options.checker.check_pinned)
present.pin = true
config_state.options.checker.check_pinned = true
local check = lazy.check({ plugins = { "present" }, wait = true, show = false })
assert(not check:has_errors())
local state = lazy.plugin_state(present)
assert(state.outdated and not state.has_updates, "missing review-only pin notice")
assert(head(present.dir) == old and vim.fn.readfile(file)[1] == original)
present.pin = nil
config_state.options.checker.check_pinned = false
lazy.restore({ plugins = { "present" }, wait = true, show = false })
assert(head(data .. "/present") == new, "restore reused stale in-memory pins")
assert(head(data .. "/missing") == old, "targeted restore changed an unrelated checkout")
lazy.update({ plugins = { "missing" }, wait = true, show = false })
local written = vim.json.decode(table.concat(vim.fn.readfile(file)))
assert(
  written.present.commit == new and written.missing.commit == new,
  "explicit update lost its lock"
)
local clean = lazy.clean({ wait = true, show = false })
assert(not clean:is_running() and not clean:has_errors())
assert(not vim.uv.fs_stat(data .. "/unused"), "unused plugin survived cleanup")
assert(head(work) == old and git("-C", work, "show", ":tracked") == "staged")
assert(vim.fn.readfile(work .. "/tracked")[1] == "working")
assert(vim.fn.readfile(work .. "/untracked")[1] == "private")
assert(vim.deep_equal(written, vim.json.decode(table.concat(vim.fn.readfile(file)))))
vim.fn.delete(root, "rf")
