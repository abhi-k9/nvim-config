-- Bare-editor fixture for window cwd inspection on Linux, macOS and Windows.
-- No plugin checkouts, interpreters, compilers or GUI are needed.
vim.opt.rtp:prepend(vim.fn.getcwd())
local settings = require("config.settings")
local workspace = require("config.workspace")
local start = vim.fn.getcwd(-1, -1)
local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
-- On macOS the temporary directory can be reached through /var or /private/var.
local root = vim.fs.normalize(assert(vim.uv.fs_realpath(tmp)), { plain = true })
local first, second = root .. "/source", root .. "/other"
vim.fn.mkdir(first, "p")
vim.fn.mkdir(second, "p")
local function normalize(path)
  return vim.fs.normalize(path, { plain = true })
end
local function directory(path)
  vim.api.nvim_cmd({ cmd = "lcd", args = { path }, magic = { file = false, bar = false } }, {})
end
local source = vim.api.nvim_get_current_win()
directory(first)
vim.cmd.tabnew()
directory(second)
local other = vim.api.nvim_get_current_win()
assert(normalize(vim.api.nvim_win_call(source, function()
  return settings.resolve("cwd")
end)) == first)
assert(normalize(vim.api.nvim_win_call(source, function()
  return settings.resolve("file")
end)) == first)
settings.configure({
  sessions = {
    suppress = function(ctx)
      return normalize(ctx.cwd) == first
    end,
  },
})
assert(
  vim.api.nvim_win_call(source, function()
    return require("config.session").suppressed("current project")
  end),
  "session policy did not receive the source window's directory"
)
local data = workspace.snapshot(source)
assert(normalize(data.window_cwd) == first, vim.inspect(data))
assert(normalize(data.debug_root) == first, vim.inspect(data))
assert(normalize(data.launch_file) == first .. "/.vscode/launch.json", vim.inspect(data))
assert(vim.api.nvim_get_current_win() == other)
assert(normalize(vim.fn.getcwd()) == second)
assert(not package.loaded.dap and not package.loaded.scoper and not package.loaded["neo-tree"])
-- grug-far uses the process cwd here. A replacement must never start
-- there on behalf of a window that requested the other directory.
local search = require("config.search")
assert(not vim.api.nvim_win_call(source, function()
  settings.configure({ search = { replace_root = second } })
  return search.replace_options()
end))

local dap = require("config.dap")
local leaf = "launch [ü] % # $HOME.json"
vim.fn.mkdir(second .. "/build", "p")
vim.fn.writefile({ "sibling" }, root .. "/" .. leaf)
vim.fn.writefile({ "target" }, second .. "/" .. leaf)
if vim.fn.has("win32") == 1 then
  settings.configure({ debug = { root = second, launch_file = [[build\..\]] .. leaf } })
  assert(vim.fn.readfile(dap.launch_file())[1] == "target")
  settings.configure({ debug = { root = [[D:\repo]], launch_file = [[\cfg\]] .. leaf } })
  assert(dap.launch_file() == normalize("D:/cfg/" .. leaf))
  settings.configure({ debug = { root = [[\\server\share\repo]], launch_file = [[..\]] .. leaf } })
  assert(dap.launch_file() == "//server/share/" .. leaf)
  settings.configure({ debug = { launch_file = "D:relative.json" } })
  assert(not pcall(dap.launch_file))
else
  assert(vim.uv.fs_symlink(second .. "/build", root .. "/alias"))
  settings.configure({
    project = { root = root .. "/alias/.." },
    debug = { root = "project", launch_file = leaf },
    search = { root = "project" },
  })
  assert(vim.fn.readfile(dap.launch_file())[1] == "target")
  assert(vim.fn.readfile(search.root("find") .. "/" .. leaf)[1] == "target")
  assert(not search.replace_accepts_root(root .. "/alias/..", root))
  assert(not pcall(settings.resolve, root .. "/missing/.."))
end
vim.cmd.tabclose()
vim.api.nvim_cmd({ cmd = "cd", args = { start }, magic = { file = false, bar = false } }, {})
vim.fn.delete(root, "rf")
print("Portable source-window context fixture passed")
