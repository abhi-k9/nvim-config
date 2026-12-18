-- Exercise the real lazy loader without starting installers or language
-- servers. Mason's automatic enable runs inside setup(); observe the config
-- available at that exact boundary, before any later FileType replay.
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/lazy.nvim")
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/scoper-lua")
local root = vim.fn.tempname()
vim.fn.mkdir(root, "p")
vim.fn.writefile({ "[]" }, root .. "/compile_commands.json")
require("scoper").setup({ project = { root = root }, lsp = { mode = "selected" } })
local revision = require("scoper").snapshot().revision
local observed
require("config.settings").configure({
  tools = { servers = { "lua_ls" } },
  lsp = {
    servers = {
      lua_ls = { settings = { Lua = { diagnostics = { globals = { "custom_global" } } } } },
      clangd = { cmd = { vim.v.progpath, "--log=error" }, cmd_env = { FINAL_POLICY = "kept" } },
    },
  },
})
local mason_started = false
package.loaded["mason"] = {
  setup = function()
    mason_started = true
  end,
}
package.loaded["mason-lspconfig"] = {
  setup = function()
    observed = {
      settings = vim.deepcopy((vim.lsp.config.lua_ls or {}).settings or {}),
      capabilities = vim.deepcopy((vim.lsp.config["*"] or {}).capabilities or {}),
      clangd = require("scoper.lsp").status(),
      environment = vim.deepcopy(vim.lsp.config.clangd.cmd_env),
      tombi_env = vim.lsp.config.tombi.cmd_env or {},
      revision = require("scoper").snapshot().revision,
    }
  end,
}
vim.go.loadplugins = true
require("lazy").setup({
  spec = {
    dofile("lua/plugins/lsp.lua"),
    dofile("lua/plugins/mason.lua"),
    -- Isolate the bridge from the eager non-server installation pass.
    { "abhi-k9/mason-tool-installer.nvim", enabled = false },
  },
  root = vim.fn.stdpath("data") .. "/lazy",
  install = { missing = false },
  checker = { enabled = false },
  change_detection = { enabled = false },
  rocks = { enabled = false },
  performance = { rtp = { reset = false } },
})
if arg[1] == "client-only" then
  require("lazy").load({ plugins = { "nvim-lspconfig" } })
  assert(not mason_started, "loading client settings also ran the package manager")
  assert(not observed, "loading client settings enabled Mason servers")
  assert(vim.lsp.config.lua_ls.settings.Lua.telemetry.enable == false)
  require("scoper.lsp").dispose()
  vim.fn.delete(root, "rf")
  io.stdout:write("independent LSP settings ready\n")
  return
end
require("lazy").load({ plugins = { "mason-lspconfig.nvim" } })
assert(mason_started, "bridge loaded before Mason")
assert(observed, "Mason's LSP setup did not run")
assert(
  vim.tbl_get(observed.settings, "Lua", "telemetry", "enable") == false,
  "LuaLS started before telemetry settings"
)
assert(
  vim.tbl_get(observed.settings, "Lua", "workspace", "checkThirdParty") == false,
  "LuaLS started before workspace settings"
)
assert(
  vim.tbl_get(observed.settings, "Lua", "completion", "callSnippet") == "Replace",
  "LuaLS started before completion settings"
)
assert(
  observed.capabilities.textDocument.completion.completionItem.snippetSupport,
  "LSP started before completion capabilities"
)
assert(
  vim.tbl_contains(observed.settings.Lua.diagnostics.globals, "custom_global"),
  "LSP started before the user's server override"
)
assert(observed.clangd.effective[1] == vim.v.progpath, "Scoper lost the final clangd executable")
assert(vim.tbl_contains(observed.clangd.effective, "--log=error"), "Scoper lost final clangd flags")
assert(type(vim.lsp.config.clangd.cmd) == "function", "Final server opts removed Scoper's provider")
assert(observed.environment.FINAL_POLICY == "kept", "Scoper lost final clangd environment")
assert(observed.tombi_env.TOMBI_OFFLINE == "true", "Tombi could block didOpen on schema downloads")
assert(revision == observed.revision, "Final LSP options reloaded scope state")
require("scoper.lsp").dispose()
vim.fn.delete(root, "rf")
io.stdout:write("LSP initialization boundary: settings and capabilities ready\n")
