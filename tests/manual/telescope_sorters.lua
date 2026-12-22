-- Run with -u NONE -l in a disposable editor (see docs/development/integration-checks.md).
-- Measure scoring only. Enumeration, sorting the final rows, previews and
-- redraws depend on the picker, the filesystem and the UI.
local plugins = arg[1] or vim.fs.joinpath(vim.fn.stdpath("data"), "lazy")
for _, name in ipairs({ "plenary.nvim", "telescope.nvim", "telescope-fzf-native.nvim" }) do
  vim.opt.rtp:prepend(vim.fs.joinpath(plugins, name))
end
local telescope = require("telescope")
telescope.setup({})
local conf = require("telescope.config").values
local fallback = conf.file_sorter
assert(fallback == conf.generic_sorter, "Review the default sorters before comparing")
telescope.load_extension("fzf")
local native = conf.file_sorter
assert(native ~= fallback and conf.generic_sorter ~= fallback, "Native sorter unavailable")

local names = {
  "src/core/Server.cpp",
  "src/client/Connect.cpp",
  "tests/unit/server_spec.lua",
  "include/common/Settings.hpp",
  "lua/modules/Session.lua",
  "docs/plugins/search-guide.md",
  "ui/components/Selector.tsx",
  "vendor/Plugin/Support.hpp",
  "lib/shared/service.py",
  "src/core/ServerTest.cpp",
}
local rows = {}
for i = 1, 50000 do
  rows[i] = { ordinal = ("projects/pkg%05d/%s"):format(i, names[(i - 1) % #names + 1]) }
end

local function run(factory, n, prompt)
  -- A fresh picker per sample avoids reusing Telescope's discarded entries.
  local sorter = factory({})
  sorter:_init()
  sorter:_start(prompt)
  local count, best, first = 0, math.huge, "-"
  local function add(score, entry)
    count = count + 1
    if score < best then
      best, first = score, entry.ordinal
    end
  end
  local function filter() end
  local start = vim.uv.hrtime()
  for i = 1, n do
    sorter:score(prompt, rows[i], add, filter)
  end
  local elapsed = (vim.uv.hrtime() - start) / 1e6
  sorter:_finish(prompt)
  sorter:_destroy()
  return elapsed, count, first
end

local function compare(n, query)
  local samples, summary = { {}, {} }, {}
  -- Discard one warm-up. Alternate the order for the nine measured pairs.
  for round = 0, 9 do
    for k = 1, 2 do
      local i = (round + k) % 2 + 1
      collectgarbage("collect")
      local ms, count, first = run(i == 1 and fallback or native, n, query)
      if round > 0 then table.insert(samples[i], ms) end
      summary[i] = ("hits=%d first=%s"):format(count, first)
    end
  end
  for i, label in ipairs({ "Lua", "C" }) do
    local times = samples[i]
    table.sort(times)
    print(
      ("%d %q %s median=%.2fms max=%.2fms %s"):format(
        n,
        query,
        label,
        times[5],
        times[9],
        summary[i]
      )
    )
  end
end

for _, n in ipairs({ 1000, 10000, 50000 }) do
  for _, query in ipairs({ "s", "srv", "scpp", "Server", "!test cpp$" }) do
    compare(n, query)
  end
end
