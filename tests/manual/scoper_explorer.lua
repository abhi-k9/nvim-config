-- Compare a trusted earlier adapter against the working tree with one pinned
-- Scoper matcher implementation. Both renderers return rows without drawing.
local repo = vim.fn.getcwd()
local baseline = vim.fs.abspath(assert(arg[1], "supply the earlier scoper_explorer.lua path"))
local checkout = dofile("tests/scoper_checkout.lua")(repo)
local check = vim.system({ "git", "-C", checkout, "diff", "--quiet", "HEAD", "--" }):wait(5000)
assert(check.code == 0 and check.signal == 0, "Cannot verify a clean Scoper cache")
vim.opt.rtp = { vim.env.VIMRUNTIME, checkout, repo }
local base = vim.fn.tempname()
local root = base .. "/project"
vim.env.XDG_DATA_HOME = base .. "/data"
vim.env.SCOPER_STATE_DIR = base .. "/state"
vim.env.SCOPER_EXECUTABLE = nil
vim.fn.mkdir(root .. "/packages/vendor", "p")
vim.api.nvim_set_current_dir(root)
local state = require("scoper.state")
state.load({ quiet = true })
state.add_paths("packages")
state.add_excludes({ "packages/vendor/**" })
state.set_enabled(true)
require("scoper")

local tree = { name = "filesystem", path = root }
-- "switch" fills the original cache, then visits a different subtree
-- without a scope edit. Both adapters see the same ordered input.
local switch = arg[2] == "switch"
local files = switch or arg[2] == "files"
local rows = { { type = "directory", path = root } }
if switch then
  tree.path = root .. "/packages"
  rows = {}
end
for i = 1, switch and 1000 or 5000 do
  local parent = i % 10 == 0 and "/packages/vendor/" or "/packages/"
  local name = "pkg" .. i
  rows[#rows + 1] = {
    type = files and "file" or "directory",
    path = root .. parent .. name,
    name = name,
    id = i,
    level = 1,
  }
end
local function runner(file)
  local renderer = {
    show_nodes = function(items)
      return items
    end,
  }
  package.loaded["neo-tree.ui.renderer"] = renderer
  local adapter = dofile(file)
  adapter.configure(
    { filesystem = { components = {
      name = function()
        return {}
      end,
    } } },
    false,
    true
  )
  if switch then
    local prior = {}
    for i = 1, 8192 do
      prior[i] = { type = "file", path = root .. "/packages/old/" .. i }
    end
    assert(
      #renderer.show_nodes(prior, { name = "filesystem", path = root .. "/packages/old" }) == #prior
    )
  end
  return function(entries)
    return renderer.show_nodes(entries or rows, tree)
  end
end

local run = { runner(baseline), runner(repo .. "/lua/config/scoper_explorer.lua") }
local expected = run[1]()
assert(
  #expected == (switch and 900 or 4501) and vim.deep_equal(expected, run[2]()),
  "different filtered entries"
)
local times = { {}, {} }
for round = 1, 46 do
  for _, index in ipairs(round % 2 == 1 and { 1, 2 } or { 2, 1 }) do
    collectgarbage("collect")
    local start = vim.uv.hrtime()
    local result = run[index]()
    local elapsed = (vim.uv.hrtime() - start) / 1e6
    assert(#result == #expected)
    if round > 6 then table.insert(times[index], elapsed) end
  end
end
for index, sample in ipairs(times) do
  table.sort(sample)
  -- luacheck: globals vim.fs.normalize
  local normalize, count = vim.fs.normalize, 0
  vim.fs.normalize = function(...)
    count = count + 1
    return normalize(...)
  end
  run[index]()
  vim.fs.normalize = normalize
  print(
    ("%s n=40 median=%.2f p95=%.2f range=%.2f..%.2f ms normalizations=%d"):format(
      index == 1 and "before" or "after",
      (sample[20] + sample[21]) / 2,
      sample[38],
      sample[1],
      sample[40],
      count
    )
  )
end
-- Exercise sustained misses separately. Warm timings can hide an expensive
-- eviction policy when the tree changes on every redraw.
if switch then
  local totals = { 0, 0 }
  for batch = 1, 32 do
    local fresh = {}
    for i = 1, 1000 do
      fresh[i] = { type = "file", path = tree.path .. "/batch" .. batch .. "/" .. i }
    end
    for _, index in ipairs(batch % 2 == 1 and { 1, 2 } or { 2, 1 }) do
      collectgarbage("collect")
      local start = vim.uv.hrtime()
      local out = run[index](fresh)
      totals[index] = totals[index] + (vim.uv.hrtime() - start) / 1e6
      assert(#out == #fresh)
    end
  end
  print(("32,000 new paths: before %.2f ms, after %.2f ms"):format(totals[1], totals[2]))
end
vim.api.nvim_set_current_dir(repo)
vim.fn.delete(base, "rf")
