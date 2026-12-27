-- A real first startup with the locked manager and Tree-sitter. Only the
-- missing plugin download is simulated. Never write into the shared cache.
local plugins = vim.fn.stdpath("data") .. "/lazy"
local root = vim.fn.tempname()
local checkout = root .. "/checkout"
vim.env.XDG_CONFIG_HOME = root .. "/unrelated-config"
vim.env.XDG_DATA_HOME = root .. "/data, α"
vim.env.XDG_CACHE_HOME = root .. "/cache"
vim.env.XDG_STATE_HOME = root .. "/state"
vim.env.NVIM_LOG_FILE = root .. "/nvim.log"
vim.env.GIT_ALLOW_PROTOCOL = "file"
vim.opt.runtimepath = { vim.env.VIMRUNTIME }
vim.opt.packpath = { vim.env.VIMRUNTIME }
vim.g.treesitter_auto_install = false

vim.fn.mkdir(checkout .. "/lua/config", "p")
vim.fn.mkdir(checkout .. "/lua/plugins", "p")
for _, module in ipairs({ "lazy", "runtime_path", "settings", "tool_intent", "util" }) do
  local file = "/lua/config/" .. module .. ".lua"
  assert(vim.uv.fs_copyfile("." .. file, checkout .. file))
end
vim.fn.writefile({ 'return { { "audit/cold-fixture" } }' }, checkout .. "/lua/plugins/probe.lua")
vim.opt.rtp:prepend(checkout)
vim.opt.rtp:append(plugins .. "/lazy.nvim")
require("lazy")
local data = vim.fn.stdpath("data")
local marker = data .. "/lazy/lazy.nvim/lua/lazy"
vim.fn.mkdir(marker, "p")
vim.fn.writefile({ "-- already loaded manager" }, marker .. "/init.lua")
local installs = 0
package.preload["lazy.manage"] = function()
  return {
    install = function()
      installs = installs + 1
      -- A build hook can refresh discovery after Lazy resets runtimepath.
      pcall(require, "cold_install_uncached_module")
      vim.fn.mkdir(data .. "/lazy/cold-fixture", "p")
    end,
  }
end
vim.go.loadplugins = true
dofile(checkout .. "/lua/config/lazy.lua")
assert(installs == 1, "fixture did not force a cold installation round")
assert(require("lazy.core.config").plugins["cold-fixture"], "spec lost after cold install reset")

-- Register the real installer without requesting parser downloads. The
-- registry entry has no repository, so installation only prepares storage.
vim.opt.rtp:append(plugins .. "/nvim-treesitter")
vim.cmd("runtime plugin/nvim-treesitter.lua")
local spec = dofile("lua/plugins/treesitter.lua")[1]
spec.config(nil, { parsers = {} })
local site = data .. "/site"
local drain = dofile("tests/fixtures/drain.lua")
local ts = require("nvim-treesitter")
local function watchers()
  return #vim.api.nvim_get_autocmds({
    event = "User",
    pattern = "TSUpdate",
    group = "user_treesitter",
  })
end
vim.api.nvim_create_autocmd("User", {
  pattern = "TSUpdate",
  callback = function()
    require("nvim-treesitter.parsers").cold_fixture = { tier = 1 }
  end,
})
-- Completion also fires TSUpdate. It must neither create the directory
-- nor consume the first real install. Prime Neovim's negative cache.
ts.get_available()
drain()
assert(not vim.uv.fs_stat(site), "startup created the parser directory")
assert(not vim.treesitter.language.add("cold_fixture"))
-- Reload with an earlier callback still queued, then start an install
-- before either the stale callback or the new one has run.
ts.get_available()
spec.config(nil, { parsers = {} })
assert(watchers() == 1, "expected one watcher after reload")
local original = vim.go.rtp
vim.cmd("TSInstall cold_fixture")
drain()
assert(vim.fn.isdirectory(site .. "/parser") == 1, "installer did not prepare storage")
assert(watchers() == 0, "first installation left a watcher behind")

-- Simulate a completed build using Neovim's own binary. Require native
-- discovery by language name, with no explicit path or intervening reload.
local bundled = assert(vim.api.nvim_get_runtime_file("parser/lua.*", false)[1])
assert(vim.uv.fs_copyfile(bundled, site .. "/parser/cold_fixture.so"))
assert(vim.treesitter.language.add("cold_fixture", { symbol_name = "lua" }))
assert(vim.go.rtp == original, "parser discovery changed runtimepath")
assert(vim.treesitter.language.add("vim"))
spec.config(nil, { parsers = {} })
assert(watchers() == 0, "a visible site needs no watcher")
io.stdout:write("checkout specs and first parser survived cold reset\n")
