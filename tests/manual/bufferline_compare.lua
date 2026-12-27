-- Use a disposable Neovim process with an attached UI. Pass the mode
-- (native, cached, barbar, cokeline or mini), the candidate checkout path
-- and optionally the buffer count. Each buffer gets 100 diagnostics.
-- See "Measure Bufferline redraws under diagnostic load" in
-- docs/development/performance.md for the comparison procedure.
assert(#vim.api.nvim_list_uis() > 0, "this probe requires an attached UI")
local kind, path = arg[1], arg[2]
local count = tonumber(arg[3] or "100")
assert(count and count >= 2 and count <= 1000 and count % 1 == 0, "expected 2..1000 buffers")
vim.opt.rtp = { vim.env.VIMRUNTIME, path, vim.fn.getcwd() }
vim.o.termguicolors = true
vim.o.swapfile = false
local started = vim.uv.hrtime()
local redraw
if kind == "barbar" then
  vim.g.barbar_auto_setup = false
  require("barbar").setup({
    animation = false,
    icons = {
      filetype = { enabled = false },
      diagnostics = {
        { enabled = true },
        { enabled = true },
        { enabled = true },
        { enabled = true },
      },
    },
  })
  redraw = function()
    require("barbar.ui.render").update(true)
    return vim.o.tabline
  end
elseif kind == "cokeline" then
  require("cokeline").setup({
    components = {
      {
        text = function(b)
          return b.filename
            .. " "
            .. b.diagnostics.errors
            .. "/"
            .. b.diagnostics.warnings
            .. "/"
            .. b.diagnostics.infos
            .. "/"
            .. b.diagnostics.hints
            .. " "
        end,
      },
    },
  })
  redraw = _G.cokeline.tabline
elseif kind == "mini" then
  require("mini.tabline").setup({ show_icons = false })
  redraw = require("mini.tabline").make_tabline_string
else
  require("bufferline").setup({
    options = {
      show_buffer_icons = false,
      diagnostics = "nvim_lsp",
      diagnostics_cache = kind == "cached",
    },
  })
  redraw = _G.nvim_bufferline
end
local setup_ms = (vim.uv.hrtime() - started) / 1e6
local buffers = {}
local root = vim.fn.tempname()
for i = 1, count do
  local b = i == 1 and vim.api.nvim_get_current_buf() or vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(b, root .. "/file_" .. i .. ".txt")
  buffers[#buffers + 1] = b
end
vim.api.nvim_set_current_buf(buffers[math.ceil(count / 2)])
local ns = vim.api.nvim_create_namespace("audit")
vim.diagnostic.config({ virtual_text = false, signs = false, underline = false })
local diags = {}
for i = 1, 100 do
  diags[i] = { lnum = 0, col = 0, message = "d", severity = (i % 4) + 1 }
end
for _, b in ipairs(buffers) do
  vim.diagnostic.set(ns, b, vim.deepcopy(diags))
end
local diagnostics = vim.diagnostic.get(nil, { namespace = ns })
local owners = {}
for _, diagnostic in ipairs(diagnostics) do
  owners[diagnostic.bufnr] = (owners[diagnostic.bufnr] or 0) + 1
end
local owner_count = vim.tbl_count(owners)
local expected = count * #diags
assert(#diagnostics == expected, ("expected %d diagnostics, got %d"):format(expected, #diagnostics))
assert(owner_count == count, ("expected %d diagnostic buffers, got %d"):format(count, owner_count))
assert(
  #vim.fn.getbufinfo({ buflisted = 1 }) == count,
  "expected exactly " .. count .. " listed buffers"
)
for _, buf in ipairs(buffers) do
  assert(owners[buf] == 100, "expected 100 independent diagnostics per buffer")
end
-- Complete queued diagnostic callbacks before priming the measured redraws.
dofile("tests/fixtures/drain.lua")(25)
for _ = 1, 3 do
  redraw()
end
local times = {}
for i = 1, 25 do
  local t = vim.uv.hrtime()
  redraw()
  times[i] = (vim.uv.hrtime() - t) / 1e6
end
table.sort(times)
local report = {
  kind = kind,
  setup_ms = setup_ms,
  median_ms = times[13],
  p95_ms = times[24],
  buffers = count,
  diagnostics = #diagnostics,
  diagnostic_buffers = owner_count,
  samples = 25,
}
-- Count calls separately so instrumentation cannot distort the timed runs.
if kind == "native" or kind == "cached" then
  -- Dense redraws can use count() without fetching the records via get().
  -- Report both so a zero get() count cannot hide a full uncached scan.
  -- luacheck: push ignore 122
  local get, enabled, tally = vim.diagnostic.get, vim.diagnostic.is_enabled, vim.diagnostic.count
  local reads, checks, counts = 0, 0, 0
  vim.diagnostic.count = function(...)
    counts = counts + 1
    return tally(...)
  end
  vim.diagnostic.get = function(...)
    reads = reads + 1
    return get(...)
  end
  vim.diagnostic.is_enabled = function(...)
    checks = checks + 1
    return enabled(...)
  end
  local ok, err = pcall(redraw)
  vim.diagnostic.get, vim.diagnostic.is_enabled, vim.diagnostic.count = get, enabled, tally
  -- luacheck: pop
  assert(ok, tostring(err))
  report.diagnostic_reads, report.enabled_checks, report.count_calls = reads, checks, counts

  local opts = require("bufferline.config").get().options
  assert(opts.diagnostics_cache == (kind == "cached"))
  local summaries = require("bufferline.diagnostics").get(opts)
  for _, buf in ipairs(buffers) do
    assert(summaries[buf].count == #diags, "wrong Bufferline summary for " .. buf)
  end
  local g = require("bufferline.groups")
  local a, b = buffers[1], buffers[2]
  vim.api.nvim_buf_set_name(a, root .. "/comma,name.txt")
  local decoy = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(decoy, root .. "/comma")
  local suffix = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(suffix, root .. "/other/name.txt")
  g.add_element("pinned", { id = a })
  local saved = vim.g.BufferlinePinnedBuffers
  g.remove_element("pinned", { id = a })
  vim.g.BufferlinePinnedBuffers = saved
  vim.api.nvim_exec_autocmds("SessionLoadPost", {})
  report.comma_pin_restored = require("bufferline").is_pinned(a)
  report.unrelated_prefix_pinned = require("bufferline").is_pinned(decoy)
  vim.g.BufferlinePinnedBuffers = vim.api.nvim_buf_get_name(b)
  vim.api.nvim_exec_autocmds("SessionLoadPost", {})
  report.second_session_pin_restored = require("bufferline").is_pinned(b)
end
return report
