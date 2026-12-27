-- Standalone native Git / Diffview+ test. Pass the locked plugin checkout.
local plugin = vim.fs.abspath(assert(arg[1], "provide the path to diffview-plus.nvim"))
local api = vim.api
local root = vim.fn.tempname()
local repo = root .. "/review space"
vim.fn.mkdir(repo, "p")
local tests = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
dofile(tests .. "/fixtures/editor_environment.lua")(vim.env)
for _, dir in ipairs({ "CACHE", "CONFIG", "DATA", "STATE" }) do
  vim.env["XDG_" .. dir .. "_HOME"] = root .. "/" .. dir
end
vim.o.swapfile = false
vim.g.config_local_file = false
vim.opt.rtp = { vim.env.VIMRUNTIME, vim.fn.getcwd(), plugin }
dofile(plugin .. "/plugin/diffview.lua")
local spec = dofile("lua/plugins/git.lua")[2]
require("diffview").setup(spec.opts())

local function git(...)
  local result = vim.system({ "git", "-C", repo, ... }, { text = true }):wait(10000)
  assert(result.code == 0, result.stderr)
  return result.stdout
end

git("init", "-q", "-b", "main")
vim.fn.mkdir(repo .. "/dir", "p")
local path, neighbor = "dir/β [ab].txt", "dir/β a.txt"
for _, file in ipairs({ path, neighbor }) do
  assert(vim.fn.writefile({ "base" }, repo .. "/" .. file) == 0)
end
git("add", ".")
git(
  "-c",
  "user.name=Review",
  "-c",
  "user.email=review@example.invalid",
  "commit",
  "--no-gpg-sign",
  "-qm",
  "base"
)
for _, file in ipairs({ path, neighbor }) do
  assert(vim.fn.writefile({ "changed" }, repo .. "/" .. file) == 0)
end
local index = git("ls-files", "--stage")
local file = repo .. "/" .. path
if vim.fn.has("win32") == 1 then file = file:gsub("/", "\\") end
api.nvim_cmd({ cmd = "edit", args = { file }, magic = { file = false, bar = false } }, {})
local win = api.nvim_get_current_win()
local review = require("config.git_review")
api.nvim_feedkeys(vim.keycode("<CR>"), "nt", false)
review.compare(true)
local function view()
  return require("diffview.lib").get_current_view()
end
assert(
  vim.wait(10000, function()
    return view() and view().panel.cur_file
  end),
  "no file comparison"
)
assert(view().files:len() == 1 and view().panel.cur_file.path == path, "wrong file selection")
review.close()
assert(win == api.nvim_get_current_win())
review.history(true, false)
assert(
  vim.wait(10000, function()
    return view() and #view().panel.entries > 0
  end),
  "no history"
)
assert(view().pinned_path == path, "wrong pinned file")
review.close()
assert(win == api.nvim_get_current_win() and index == git("ls-files", "--stage"))
print("Native Git review path fixture passed")
