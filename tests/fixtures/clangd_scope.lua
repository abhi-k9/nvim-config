-- Use an isolated directory containing smoke.cpp. Shared by the native
-- Windows debugger fixture and the standalone Linux/macOS walkthrough.
local root, repo = assert(vim.env.NATIVE_ROOT), assert(vim.env.NATIVE_REPO)
assert(vim.uv.fs_realpath(root) == vim.uv.fs_realpath(vim.fn.getcwd()))
assert(vim.fn.filereadable("smoke.cpp") == 1)
vim.opt.rtp:prepend(repo)
vim.env.SCOPER_STATE_DIR = nil
vim.opt.rtp:prepend(dofile(repo .. "/tests/scoper_checkout.lua")(repo))
vim.cmd("runtime plugin/scoper.lua")
vim.cmd("filetype on")

local source = vim.fs.joinpath(root, "smoke.cpp")
local function generate(path, flag)
  assert(vim.fn.filereadable(path) == 0, "use an empty test project")
  local rows = {}
  for _, file in ipairs({ source, vim.fs.joinpath(root, "skip.cpp"), source }) do
    rows[#rows + 1] = { directory = root, file = file, arguments = { "clang++", flag, "-c", file } }
  end
  assert(vim.fn.writefile({ vim.json.encode(rows) }, path) == 0)
end
generate("compile_commands.json", "-DDEBUG")
generate("release build.json", "-DRELEASE")
vim.lsp.config("clangd", { cmd = { "clangd" }, filetypes = { "cpp" }, root_dir = root })
local scoper = require("scoper")
scoper.setup({
  executable = false,
  lsp = {
    mode = "filtered",
    startup = "prepare",
    watch = false,
    debounce_ms = 60000,
    prepare_timeout_ms = 15000,
  },
})
vim.cmd.ScoperAdd("smoke.cpp")
if not require("scoper.state").is_enabled() then vim.cmd.ScoperToggle() end
assert(scoper.is_in_scope(source) and not scoper.is_in_scope("skip.cpp"))
vim.lsp.enable("clangd")
vim.cmd.edit("smoke.cpp")
local buf = vim.api.nvim_get_current_buf()
local function wait_for_client(previous)
  local id
  assert(
    vim.wait(20000, function()
      local clients = vim.lsp.get_clients({ name = "clangd" })
      local c = clients[1]
      if #clients == 1 and c.initialized and c.id ~= previous and c.attached_buffers[buf] then
        id = c.id
        return true
      end
    end, 20),
    "clangd did not attach one initialized replacement"
  )
  return id
end

local lsp = require("scoper.lsp")
local function verify(flag)
  local status = scoper.status_snapshot().lsp
  assert(
    status.freshness == "ready" and status.kept == 2 and status.total == 3,
    vim.inspect(status)
  )
  assert(vim.tbl_contains(status.effective, "--compile-commands-dir=" .. status.dir))
  for _, item in ipairs(status.effective) do
    assert(not item:find("query-driver", 1, true))
  end
  local contents = vim.fn.readfile(status.dir .. "/compile_commands.json")
  local rows = vim.json.decode(table.concat(contents, "\n"))
  assert(#rows == 2)
  for _, row in ipairs(rows) do
    assert(row.file == source and row.arguments[2] == flag)
  end
end
local id = wait_for_client(nil)
verify("-DDEBUG")
for _, release in ipairs({ true, false }) do
  if release then
    scoper.select_database("release build.json")
  else
    scoper.select_database(nil)
  end
  vim.cmd.ScoperLspReload()
  id = wait_for_client(id)
  verify(release and "-DRELEASE" or "-DDEBUG")
  -- An automatic refresh of the same object must leave the client intact.
  lsp.reload_clangd({ auto = true })
  assert(vim.wait(5000, function()
    return not lsp._reloading
  end, 10))
  assert(wait_for_client(nil) == id)
end
vim.lsp.enable("clangd", false)
lsp.dispose()
print("Verified native clangd build switches, cache hits and filtered rows")
