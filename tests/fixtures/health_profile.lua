-- Run the command with the actual Lazy event handlers and an empty Mason root.
-- Assert again after FileType, which fires after the report has been populated.
if arg[1] == "portable" then vim.env.NVIM_TEST_CONFIG = vim.fn.stdpath("config") end
dofile("tests/minimal_init.lua")
local registry = require("mason-registry")
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
require("mason.settings").current.install_root_dir = dir
local refresh = 0
registry.refresh = function()
  refresh = refresh + 1
end
registry.update = registry.refresh
local intent = require("config.tool_intent")
local profile = intent.resolved()
local wanted = intent.packages(profile.servers, profile.packages)
local missing = intent.missing_packages(wanted, registry)
assert(#missing == 22)
assert(not package.loaded["mason-lspconfig"])
local path = vim.env.PATH
vim.env.PATH = dir
vim.cmd("checkhealth config")
local report = vim.api.nvim_get_current_buf()
assert(vim.wait(8000, function()
  return vim.bo[report].filetype == "checkhealth"
end))
vim.env.PATH = path
local text = table.concat(vim.api.nvim_buf_get_lines(report, 0, -1, false), "\n")
assert(refresh == 0 and not package.loaded["mason-lspconfig"], "health activated the LSP bridge")
assert(not text:find("Failed to run healthcheck", 1, true), text)
for _, entry in ipairs(missing) do
  local name = entry:match("^missing mason (.+)$")
  assert(text:find(name .. " — missing", 1, true), entry .. " omitted")
end
assert(#vim.fn.readdir(dir) == 0)
vim.fn.delete(dir, "rf")
-- A later scratch FileType still has to load the bridge.
vim.cmd.enew()
vim.bo.filetype = "lua"
assert(package.loaded["mason-lspconfig"], "missed the first ordinary filetype")
io.stdout:write("all requirements accounted for\n")
