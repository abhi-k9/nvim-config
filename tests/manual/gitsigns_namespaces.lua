-- Standalone upstream reproducer. Run with -u NONE -i NONE -l, the plugin
-- checkout and optionally --check to require a fix for retained names.
local api = vim.api
vim.opt.rtp:prepend(vim.fs.abspath(assert(arg[1], "provide the Gitsigns checkout")))
vim.o.swapfile = false
for _, key in ipairs({ "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR" }) do
  vim.env[key] = nil
end
local root = vim.fn.tempname()
local function git(...)
  local result = vim.system({ "git", "-C", root, ... }):wait(10000)
  assert(result.code == 0, result.stderr)
end

local function names()
  local count = 0
  for name in pairs(api.nvim_get_namespaces()) do
    if name:match("^gitsigns_removed_win_") then count = count + 1 end
  end
  return count
end

local function probe()
  git("init", "-q")
  local path = root .. "/clean.txt"
  assert(vim.fn.writefile({ "one", "two" }, path) == 0)
  git("add", "clean.txt")
  git(
    "-c",
    "user.name=Test",
    "-c",
    "user.email=test@example.invalid",
    "commit",
    "--no-gpg-sign",
    "-qm",
    "base"
  )
  local gs = require("gitsigns")
  gs.setup()
  vim.cmd.edit(path)
  -- The first diff, not just repository discovery, enables window rendering.
  assert(
    vim.wait(5000, function()
      return (vim.b.gitsigns_status_dict or {}).changed == 0
    end),
    "missing initial diff"
  )
  vim.cmd("redraw!")
  local before = names()
  local handlers = #api.nvim_get_autocmds({ event = "WinClosed" })
  for _ = 1, 400 do
    vim.cmd.split()
    vim.cmd("redraw!")
    vim.cmd.close()
  end
  local after = names()
  assert(#api.nvim_get_autocmds({ event = "WinClosed" }) == handlers)
  gs.detach()
  assert(not vim.b.gitsigns_status_dict)
  local marks = #api.nvim_buf_get_extmarks(0, -1, 0, -1, { type = "virt_lines" })
  print(
    ("Gitsigns namespaces %d -> %d -> %d after detach, %d virtual lines"):format(
      before,
      after,
      names(),
      marks
    )
  )
  assert(marks == 0, "detached previews survived")
  if arg[2] == "--check" then assert(after == before, "clean splits allocated preview names") end
end

assert(vim.fn.mkdir(root, "p") == 1)
local ok, err = xpcall(probe, debug.traceback)
vim.fn.delete(root, "rf")
if not ok then error(err) end
