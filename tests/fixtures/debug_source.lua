-- Use this checkout's real plugins and Lua parser in both Plenary and the native
-- smoke run. Only the stopped frame is synthetic. File magic stays off when
-- opening the sibling so the fixture itself never resolves a wildcard.
local api = vim.api
require("lazy").load({ plugins = { "nvim-treesitter", "nvim-dap-virtual-text", "nvim-dap-ui" } })
-- Test runs disable parser installation. Read the locked checkout's locals
-- query directly, just as an installed Lua grammar would.
local queries = require("lazy.core.config").plugins["nvim-treesitter"].dir .. "/runtime"
local added_queries = not vim.tbl_contains(vim.opt.runtimepath:get(), queries)
if added_queries then vim.opt.runtimepath:append(queries) end
local virtual = require("nvim-dap-virtual-text")
local ns = assert(api.nvim_get_namespaces()["nvim-dap-virtual-text"])
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local sibling = dir .. "/sample1.lua"
local path = dir .. "/sample[1].lua"
vim.fn.writefile({ "local x = 1" }, sibling)
vim.fn.writefile({ "local x = 2" }, path)
vim.cmd("tabnew")
vim.cmd.edit({ args = { sibling }, magic = { file = false } })
local other = api.nvim_get_current_buf()
local frame = {
  id = 1,
  line = 1,
  column = 7,
  source = { path = path },
  scopes = { { variables = { { name = "x", value = "42" } } } },
}
local function marks(buf)
  return api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
end
local function refresh()
  local count = #api.nvim_list_bufs()
  virtual.refresh({ current_frame = frame })
  assert(#marks(other) == 0, "literal brackets matched sample1.lua")
  assert(#api.nvim_list_bufs() == count, "rendering created a buffer")
end
refresh()
-- Explicit navigation may load the target. Reopening a file URI must keep
-- the original buffer and unsaved text, including on a native Windows drive.
local context = {}
local client = require("dapui.client.lib")({
  variables = {
    context = function()
      return context
    end,
  },
})
local function jump()
  local done, failure
  require("nio").run(function()
    client.jump_to_frame(frame, false)
  end, function(ok, err)
    if not ok then failure = err end
    done = true
  end)
  assert(
    vim.wait(3000, function()
      return done
    end),
    "source navigation timed out"
  )
  if failure then error(failure) end
end
jump()
local target = api.nvim_get_current_buf()
assert(
  target ~= other and api.nvim_get_current_line() == "local x = 2",
  "jump missed literal source"
)
api.nvim_set_current_line("local x = 3")
local uri = vim.uri.from_fname(path)
-- A second URL in a query must not be mistaken for the file authority.
for _, name in ipairs({ uri, uri:gsub("^file:///", "file:/") .. "?from=https://example.org" }) do
  api.nvim_set_current_buf(other)
  frame.source.path = name
  jump()
  assert(api.nvim_get_current_buf() == target and api.nvim_get_current_line() == "local x = 3")
  refresh()
  local values = marks(target)
  assert(#values == 1 and values[1][4].virt_text[1][1] == "x = 42", vim.inspect(values))
end
assert(vim.fn.readfile(path)[1] == "local x = 2")
assert(api.nvim_buf_get_lines(other, 0, 1, false)[1] == "local x = 1")
if vim.fn.has("win32") == 1 then
  local matches = require("dapui.source").matches
  assert(matches([[\\server\share\sample[1].lua]], "//server/share/sample[1].lua"))
  frame.source.path = path:gsub("\\", "/")
  refresh()
  assert(#marks(target) == 1)
end
virtual.refresh()
vim.cmd("tabclose!")
for _, buf in ipairs({ other, target }) do
  if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
end
vim.fn.delete(dir, "rf")
-- Opening Lua files may have loaded other plugins. Keep their runtime paths.
if added_queries then vim.opt.runtimepath:remove(queries) end
