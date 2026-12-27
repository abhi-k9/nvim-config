-- Standalone upstream reproducer. Run with -u NONE -i NONE -l, the plugin
-- checkout, optionally --cycles=N and --check to require bounded names.
local api = vim.api
vim.opt.rtp:prepend(vim.fs.abspath(assert(arg[1], "provide the Gitsigns checkout")))
local cycles, check = 400, false
for i = 2, #arg do
  if arg[i] == "--check" then
    check = true
  else
    cycles = tonumber(arg[i]:match("^%-%-cycles=(%d+)$"))
    assert(cycles and cycles > 0 and cycles <= 100000, "expected --cycles=1..100000 or --check")
  end
end
vim.o.swapfile = false
local tests = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
dofile(tests .. "/fixtures/editor_environment.lua")(vim.env)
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

local function live_handles()
  local timers, processes = 0, 0
  vim.uv.walk(function(handle)
    if handle:is_closing() or not handle:is_active() then return end
    local kind = handle:get_type()
    if kind == "timer" then timers = timers + 1 end
    if kind == "process" then processes = processes + 1 end
  end)
  return timers, processes
end

-- Sample before enumerating names. Building a Lua copy of the namespace
-- registry can itself raise the allocator's high-water mark.
local function sample()
  local heap = collectgarbage("count")
  collectgarbage("collect")
  local collected = collectgarbage("count")
  local rss = vim.uv.resident_set_memory()
  local timers, processes = live_handles()
  return {
    names = names(),
    heap = math.floor(heap),
    collected = math.floor(collected),
    rss = rss and math.floor(rss / 1024),
    timers = timers,
    processes = processes,
    handlers = #api.nvim_get_autocmds({ event = "WinClosed" }),
  }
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
  local idle_timers, idle_processes = live_handles()
  local gs = require("gitsigns")
  gs.setup()
  vim.cmd.edit(path)
  -- Finish the first diff and its debounce before taking the baseline.
  -- Both handle checks need interval zero. Neovim 0.13 otherwise creates
  -- a polling timer inside vim.wait, which counts as a live fixture timer.
  assert(
    vim.wait(5000, function()
      local timers, processes = live_handles()
      return (vim.b.gitsigns_status_dict or {}).changed == 0
        and timers <= idle_timers
        and processes <= idle_processes
    end, 0),
    "initial diff did not settle"
  )
  vim.cmd("redraw!")
  local before = sample()
  for _ = 1, cycles do
    vim.cmd.split()
    vim.cmd("redraw!")
    vim.cmd.close()
  end
  local after = sample()
  assert(after.handlers == before.handlers, "WinClosed handler count changed")
  gs.detach()
  assert(not vim.b.gitsigns_status_dict, "buffer still attached")
  local detached = sample()
  local marks = #api.nvim_buf_get_extmarks(0, -1, 0, -1, { type = "virt_lines" })
  print(
    ("Gitsigns namespaces %d -> %d -> %d after detach, %d virtual lines"):format(
      before.names,
      after.names,
      detached.names,
      marks
    )
  )
  assert(marks == 0, "detached previews survived")
  assert(#api.nvim_buf_get_extmarks(0, -1, 0, -1, {}) == 0, "clean buffer retained extmarks")
  print(vim.json.encode({ cycles = cycles, before = before, after = after, detached = detached }))
  -- Process completion may still be queued. Do not gate on RSS or heap size.
  assert(
    vim.wait(2000, function()
      local timers, processes = live_handles()
      return processes <= before.processes and timers <= before.timers
    end, 0),
    "active processes or timers did not settle"
  )
  if check then assert(after.names == before.names, "clean splits allocated preview names") end
end

assert(vim.fn.mkdir(root, "p") == 1)
local ok, err = xpcall(probe, debug.traceback)
vim.fn.delete(root, "rf")
if not ok then error(err) end
