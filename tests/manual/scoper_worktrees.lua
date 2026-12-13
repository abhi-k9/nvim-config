-- Run from the repository root with -u NONE -i NONE -l. Both worktrees,
-- their databases and all project state live in Neovim's temporary area.
local repo = vim.fn.getcwd()
local rows = tonumber(arg[1] or "3")
assert(rows and rows >= 3 and rows <= 500000 and rows % 1 == 0, "expected 3..500000 rows")
assert(vim.fn.executable("clangd") == 1, "clangd is required")
local checkout = dofile("tests/scoper_checkout.lua")(repo)
local check = vim.system({ "git", "-C", checkout, "diff", "--quiet", "HEAD", "--" }):wait(5000)
assert(check.code == 0 and check.signal == 0, "Cannot verify a clean Scoper cache")
local base = vim.fn.tempname()
vim.fn.mkdir(base, "p")
base = assert(vim.uv.fs_realpath(base))
for _, name in ipairs({ "DATA", "CACHE", "STATE", "CONFIG" }) do
  vim.env["XDG_" .. name .. "_HOME"] = base .. "/" .. name
end
for _, name in ipairs({
  "SCOPER_STATE_DIR",
  "SCOPER_EXECUTABLE",
  "GIT_DIR",
  "GIT_WORK_TREE",
  "GIT_INDEX_FILE",
  "GIT_COMMON_DIR",
}) do
  vim.env[name] = nil
end
-- Keep user hooks and signing defaults out of the temporary repository.
vim.env.GIT_CONFIG_GLOBAL = base .. "/empty.gitconfig"
vim.env.GIT_CONFIG_NOSYSTEM = "1"
local function git(...)
  local result = vim.system({ "git", ... }, { cwd = base, text = true }):wait(10000)
  assert(result.code == 0, result.stderr)
end
local a, b = base .. "/tree A", base .. "/tree B"
git("init", "-q", "-b", "main", a)
assert(vim.fn.writefile({ "int main() { return 0; }" }, a .. "/smoke.cpp") == 0)
git("-C", a, "add", "smoke.cpp")
git(
  "-C",
  a,
  "-c",
  "user.name=Test",
  "-c",
  "user.email=test@example.invalid",
  "commit",
  "--no-gpg-sign",
  "-qm",
  "fixture"
)
git("-C", a, "worktree", "add", "-qb", "review", b)

-- Duplicate the selected translation unit at opposite ends of each database.
-- Stream the fixture so setup stays independent of the plugin's memory use.
local function database(dir, name, flag)
  local file = assert(io.open(dir .. "/" .. name, "wb"))
  assert(file:write("["))
  for i = 1, rows do
    local src = dir .. "/" .. ((i == 1 or i == rows) and "smoke.cpp" or ("skip" .. i .. ".cpp"))
    local item = { directory = dir, file = src, arguments = { "clang++", flag, "-c", src } }
    assert(file:write(vim.json.encode(item), i == rows and "]" or ",\n"))
  end
  assert(file:close())
end
for _, dir in ipairs({ a, b }) do
  database(dir, "compile_commands.json", "-DDEBUG")
  database(dir, "release build.json", "-DRELEASE")
end

vim.opt.rtp = { vim.env.VIMRUNTIME, repo, checkout }
vim.cmd("runtime plugin/scoper.lua")
vim.cmd("filetype on")
vim.api.nvim_set_current_dir(a)
vim.lsp.config("clangd", {
  cmd = { "clangd", "--background-index=false" },
  filetypes = { "cpp" },
  root_markers = { ".git" },
})
local scoper = require("scoper")
local opts = dofile(repo .. "/lua/plugins/scoper.lua")[1].opts()
opts.lsp = {
  mode = "filtered",
  startup = "prepare",
  watch = false,
  debounce_ms = 60000,
  prepare_timeout_ms = 60000,
}
scoper.setup(opts)

local function same(left, right)
  return assert(vim.uv.fs_realpath(left)) == assert(vim.uv.fs_realpath(right))
end
local function visit(dir)
  vim.cmd.cd(vim.fn.fnameescape(dir))
  assert(same(scoper.status_snapshot().root, dir))
end
local function open(dir)
  visit(dir)
  vim.cmd.ScoperAdd("smoke.cpp")
  if not scoper.status_snapshot().enabled then vim.cmd.ScoperToggle() end
  vim.cmd.edit("smoke.cpp")
end
local function client(dir, previous)
  local id
  assert(
    vim.wait(65000, function()
      for _, c in ipairs(vim.lsp.get_clients({ name = "clangd" })) do
        if c.initialized and same(c.root_dir, dir) and c.id ~= previous then
          id = c.id
          return true
        end
      end
    end, 20),
    "clangd did not initialize in " .. dir
  )
  return id
end
local function verify(dir, flag)
  local s = scoper.status_snapshot().lsp
  assert(s.freshness == "ready" and s.kept == 2 and s.total == rows, vim.inspect(s))
  local filtered =
    vim.json.decode(table.concat(vim.fn.readfile(s.dir .. "/compile_commands.json"), "\n"))
  assert(#filtered == 2)
  for _, item in ipairs(filtered) do
    assert(same(item.file, dir .. "/smoke.cpp") and item.arguments[2] == flag)
  end
end
local function release(dir, previous)
  scoper.select_database("release build.json")
  vim.cmd.ScoperLspReload()
  local id = client(dir, previous)
  verify(dir, "-DRELEASE")
  return id
end

vim.lsp.enable("clangd")
open(a)
local first = client(a)
verify(a, "-DDEBUG")
vim.cmd.tabnew()
vim.cmd.tcd(vim.fn.fnameescape(b))
-- A Git review changes tab cwd. The default Scoper project follows global cwd.
local info = require("config.workspace").snapshot()
assert(same(info.window_cwd, b) and same(info.tab_cwd, b))
assert(same(info.global_cwd, a) and same(info.project_root, a) and same(info.scope.root, a))
-- Start the global switch from a different effective cwd. A direct :cd B
-- from :tcd B can suppress DirChanged on Neovim 0.13, leaving Scoper on A.
vim.cmd.tcd(vim.fn.fnameescape(a))
open(b)
local second = client(b)
verify(b, "-DDEBUG")
assert(client(a) == first)
second = release(b, second)
assert(client(a) == first)
vim.cmd.tabprevious()
visit(a)
release(a, first)
assert(client(b) == second)
assert(#vim.lsp.get_clients({ name = "clangd" }) == 2)
vim.lsp.enable("clangd", false)
require("scoper.lsp").dispose()
vim.api.nvim_set_current_dir(repo)
print("Verified two worktrees, independent build switches and " .. rows .. " rows per database")
