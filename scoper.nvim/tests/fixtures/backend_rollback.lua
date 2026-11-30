local phase = arg[1]
local rust = phase == "inspect-rust" or phase == "edit-rust"
local repo = vim.env.SCOPER_TEST_REPO
vim.opt.rtp:prepend(repo)
vim.opt.rtp:prepend(repo .. "/scoper.nvim")
require("config.settings").bootstrap(vim.fn.stdpath("config"))
local spec = dofile(repo .. "/lua/plugins/scoper.lua")[1]
if not rust then
  local system = vim.system
  vim.system = function(argv, ...)
    assert(not vim.fs.basename(argv[1]):match("^scoper"), "Lua startup probed the CLI")
    return system(argv, ...)
  end
  package.preload["scoper.native"] = function()
    error("Lua startup loaded the native adapter")
  end
end
spec.config(spec, spec.opts())
local backend = require("scoper.backend")
assert(backend.name == (rust and "rust" or "legacy") and not backend.diagnostic, backend.diagnostic)
local scoper = require("scoper")
local db = vim.fs.joinpath(scoper.snapshot().root, "compile_commands.json")
if phase == "create" then
  assert(scoper.new("review").persisted)
  assert(scoper.add({ "src/**" }).persisted)
  assert(scoper.exclude({ "generated" }).persisted)
  assert(scoper.select_database(db).persisted)
  if not scoper.snapshot().enabled then assert(scoper.toggle().persisted) end
else
  local snapshot = scoper.snapshot()
  assert(snapshot.scope == "review" and snapshot.enabled and snapshot.database == db)
  assert(vim.tbl_contains(snapshot.definition.include, "src/**"))
  assert(vim.tbl_contains(snapshot.definition.exclude, "generated") and not snapshot.unsaved)
  if rust then
    if phase == "edit-rust" then assert(scoper.exclude({ "vendor" }).persisted) end
  else
    assert(vim.tbl_contains(snapshot.definition.exclude, "vendor"))
    if phase == "edit-legacy" then assert(scoper.add({ "tests/**" }).persisted) end
    if phase == "verify" then assert(vim.tbl_contains(snapshot.definition.include, "tests/**")) end
  end
end
