-- Run as a separate editor after preparing the locked plugins. Never let
-- the fixture update the shared cache or contact an external Git remote.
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
  assert(r.code == 0, r.stderr)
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
vim.fn.writefile(
  { "return { plugin_specs = function() return {} end }" },
  config .. "/lua/config/settings.lua"
)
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
require("lazy").restore({ plugins = { "present" }, wait = true, show = false })
assert(head(data .. "/present") == new, "restore reused stale in-memory pins")
assert(head(data .. "/missing") == old, "targeted restore changed an unrelated checkout")
require("lazy").update({ plugins = { "missing" }, wait = true, show = false })
local written = vim.json.decode(table.concat(vim.fn.readfile(file)))
assert(
  written.present.commit == new and written.missing.commit == new,
  "explicit update lost its lock"
)
vim.fn.delete(root, "rf")
