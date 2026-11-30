-- Run from the checkout root. All state and migration paths are disposable.
local mode, exe, library =
  arg[1], vim.fn.fnamemodify(arg[2], ":p"), vim.fn.fnamemodify(arg[3], ":p")
vim.opt.rtp:prepend(vim.fn.getcwd() .. "/scoper.nvim")
local tmp = vim.fn.tempname()
for _, kind in ipairs({ "DATA", "CONFIG", "STATE", "CACHE" }) do
  vim.env["XDG_" .. kind .. "_HOME"] = tmp .. "/" .. kind
end
vim.env.SCOPER_STATE_DIR = tmp .. "/portable"
local root, other = tmp .. "/Project ü", tmp .. "/other"
vim.fn.mkdir(root .. "/src", "p")
vim.fn.mkdir(other, "p")
vim.api.nvim_set_current_dir(root)
local scoper, state = require("scoper"), require("scoper.state")
local opts = { mode = mode == "legacy" and "legacy" or "rust", executable = exe, library = library }
if mode == "missing-cli" then opts.executable = exe .. ".missing" end
if mode == "missing-library" then opts.library = library .. ".missing" end
if mode == "incompatible-abi" then
  local ffi = require("ffi")
  local load_library = ffi.load
  ffi.load = function(path, ...)
    if path ~= library then return load_library(path, ...) end
    return {
      scoper_matcher_abi = function()
        return 2
      end,
    }
  end
end
if mode == "incompatible" then
  local system = vim.system
  vim.system = function(argv, ...)
    if argv[1] == exe and argv[2] == "version" then
      return {
        wait = function()
          return {
            code = 0,
            signal = 0,
            stdout = vim.json.encode({ protocol = 1, ok = true, result = { protocols = { 2 } } }),
          }
        end,
      }
    end
    return system(argv, ...)
  end
end
scoper.setup({ backend = opts, default_excludes = { "build" } })
local backend = require("scoper.backend")
assert(backend.name == (mode == "rust" and "rust" or "legacy"), backend.diagnostic)
if mode ~= "rust" and mode ~= "legacy" then
  assert(backend.diagnostic and vim.fn.execute("messages"):find("Scoper is using Lua", 1, true))
end
assert(vim.deep_equal(scoper.snapshot().definition.exclude, { "build" }))
local events = {}
vim.api.nvim_create_autocmd("User", {
  pattern = "ScoperChanged",
  callback = function(ev)
    events[#events + 1] = ev.data
  end,
})
vim.cmd("runtime plugin/scoper.lua")
vim.cmd.ScoperNew("sample")
local n, missing, result = state.add_paths({ "src", "future" })
assert(n == 2 and #missing == 1 and result.persisted)
assert(scoper.toggle().persisted)
local captured = scoper.matcher()
local excluded = scoper.excluded_directory_matcher()
local system = vim.system
vim.system = function()
  error("per-candidate subprocess")
end
for i = 1, 64 do
  assert(captured("src/" .. i) and excluded("other/" .. i))
end
vim.system = system
local notes = {}
local notify = vim.notify
vim.notify = function(msg)
  notes[#notes + 1] = msg
end
scoper.replace()
vim.notify = notify
assert(table.concat(notes):find("scoped replace is unavailable", 1, true))
local source = scoper.snapshot().root .. "/compile_commands.json"
local rows = {
  { directory = scoper.snapshot().root, file = "src/a.c", arguments = { "cc", "-c", "src/a.c" } },
  {
    directory = scoper.snapshot().root,
    file = "other/b.c",
    arguments = { "cc", "-c", "other/b.c" },
  },
}
assert(vim.fn.writefile({ vim.json.encode(rows) }, source) == 0)
assert(scoper.select_database(source).persisted)
local pipeline = require("scoper.pipeline")
if mode == "rust" then
  assert(vim.tbl_contains(pipeline._worker_cmd("request", "reply"), library))
  require("scoper.cdb").filter = function()
    error("unexpected synchronous Lua filter")
  end
end
local output, info, done
pipeline._filter_async(function(dir, detail)
  output, info, done = dir, detail, true
end, { no_sync = true })
assert(
  vim.wait(15000, function()
    return done
  end),
  "worker timeout"
)
assert(output, info)
local data =
  vim.json.decode(table.concat(vim.fn.readfile(output .. "/compile_commands.json"), "\n"))
assert(#data == 1 and data[1].file == "src/a.c")
assert(scoper.use("default").persisted)
assert(captured("src/a") and not captured("other/a") and scoper.matcher()("other/a"))
assert(events[#events].scope == "default" and scoper.lualine())
if mode == "rust" then
  root = scoper.snapshot().root
  local read = assert(backend.api(root, "state.read"))
  local expected_key = require("scoper.util").cwd_hash(require("scoper.path").key(root))
  assert(
    vim.fs.basename(vim.fs.normalize(read.path)) == expected_key .. ".json",
    "legacy store key differs"
  )
  local lock = read.path .. ".lock"
  vim.fn.mkdir(lock, "p")
  vim.fn.writefile({ "fixture" }, lock .. "/owner-fixture")
  assert(not scoper.new("local").persisted)
  vim.api.nvim_set_current_dir(other)
  assert(scoper.snapshot().scope == "default")
  assert(captured("src/a") and excluded("other"))
  vim.api.nvim_set_current_dir(root)
  assert(scoper.snapshot().scope == "local" and scoper.snapshot().unsaved)
  vim.fn.delete(lock, "rf")
  assert(state.save())
  -- An independent CLI mutation wins after a new busy publication.
  vim.fn.mkdir(lock, "p")
  vim.fn.writefile({ "fixture" }, lock .. "/owner-fixture")
  assert(not scoper.new("overlay").persisted)
  vim.fn.delete(lock, "rf")
  assert(backend.api(root, "scope.create", { name = "external" }))
  local saved, failure = state.save()
  assert(not saved and failure.reason == "conflict")
  assert(scoper.snapshot().scope == "overlay" and not scoper.reload().applied)
  assert(scoper.reload({ force = true }).persisted and scoper.snapshot().scope == "external")
  assert(backend.recovery and backend.state_api ~= backend.api)
  -- A successful publication whose reply was lost is still an uncertain write.
  local transaction, writes = backend.state_api, 0
  backend.state_api = function(project, op, ...)
    local reply, err, code = transaction(project, op, ...)
    if op == "state.replace" then
      assert(reply, err)
      writes = writes + 1
      error("lost native reply")
    end
    return reply, err, code
  end
  assert(scoper.reload({ force = true }).persisted)
  assert(not scoper.new("uncertain").persisted and scoper.snapshot().unsaved and writes == 1)
  assert(assert(backend.api(root, "state.read")).state.active == "uncertain")
  assert(not scoper.reload().applied)
  backend.state_api = transaction
  assert(scoper.reload({ force = true }).persisted)
  -- The repair must not replace a valid document installed after the plan.
  local original = vim.fn.readfile(read.path, "b")
  assert(vim.fn.writefile({ "[]" }, read.path, "b") == 0)
  local plan = assert(transaction(root, "state.recovery-plan"))
  assert(vim.fn.writefile(original, read.path, "b") == 0)
  assert(not transaction(root, "state.recover", {}, plan.version))
  assert(vim.deep_equal(original, vim.fn.readfile(read.path, "b")))
  assert(vim.fn.writefile({ "[]" }, read.path, "b") == 0)
  assert(scoper.reload({ force = true }).persisted)
  assert(vim.deep_equal(scoper.snapshot().definition.exclude, { "build" }))
  local backups = vim.fn.glob(read.path .. ".corrupt-*", false, true)
  assert(#backups == 1 and vim.deep_equal(vim.fn.readfile(backups[1], "b"), { "[]" }))
  assert(vim.fn.writefile({ '{"schema_version":99}' }, read.path) == 0)
  assert(scoper.reload({ force = true }).reason == "unsupported_schema")
  assert(not scoper.new("blocked").persisted)
  assert(vim.fn.readfile(read.path)[1] == '{"schema_version":99}')
end
vim.api.nvim_set_current_dir(vim.fn.fnamemodify(tmp, ":h"))
vim.fn.delete(tmp, "rf")
print(mode .. " entry points passed")
