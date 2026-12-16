-- Run under the host spec and the attached native UI. Only the transport is
-- synthetic. Neovim negotiates offsets, attaches and installs the real gr map.
local api = vim.api
local previous = vim.env.FORK_TAG
vim.env.FORK_TAG = "expanded"
local path = vim.fn.tempname() .. " $FORK_TAG é % # [x].txt"
vim.fn.writefile({ "origin", "disk" }, path)
vim.cmd("tabnew")
vim.cmd.edit({ args = { path }, magic = { file = false } })
local buf = api.nvim_get_current_buf()
api.nvim_buf_set_lines(buf, 1, 2, false, { "🙂x unsaved" })

local range = { start = { line = 1, character = 2 }, ["end"] = { line = 1, character = 3 } }
local function server(dispatch)
  local stopped, id = false, 0
  return {
    request = function(method, params, reply)
      id = id + 1
      local result
      if method == "initialize" then
        result = {
          capabilities = {
            referencesProvider = true,
            definitionProvider = true,
            documentSymbolProvider = true,
            positionEncoding = "utf-16",
          },
        }
      elseif method == "textDocument/references" or method == "textDocument/definition" then
        result = { { uri = params.textDocument.uri, range = range } }
      elseif method == "textDocument/documentSymbol" then
        result = { { name = "x", kind = 13, range = range, selectionRange = range } }
      end
      vim.schedule(function()
        reply(nil, result)
      end)
      return true, id
    end,
    notify = function()
      return true
    end,
    is_closing = function()
      return stopped
    end,
    terminate = function()
      stopped = true
      dispatch.on_exit(0, 0)
    end,
  }
end

local id = assert(
  vim.lsp.start({ name = "config-references", cmd = server, root_dir = vim.fs.dirname(path) })
)
assert(
  vim.wait(3000, function()
    return vim.fn.maparg("gr", "n", false, true).buffer == 1
  end),
  "missing buffer-local references mapping"
)
local function check_target(mode)
  local item
  assert(
    vim.wait(3000, function()
      if vim.bo.filetype ~= "trouble" then return false end
      local items = require("trouble").get_items(mode)
      if #items == 1 then item = items[1] end
      return item ~= nil
    end),
    "missing focused " .. mode .. " result"
  )
  local name = vim.fs.normalize(api.nvim_buf_get_name(buf), { plain = true })
  assert(name:find("$FORK_TAG", 1, true) and item.filename == name, item.filename)
  assert(item.buf == buf and vim.deep_equal(item.pos, { 2, 4 }), "incorrect target in " .. mode)
  return item
end

vim.cmd.normal("gr")
local reference = check_target("lsp_references")
assert(reference.text == "🙂x unsaved", "reference missed the modified buffer")
vim.cmd.normal("G")
api.nvim_feedkeys(vim.keycode("<CR>"), "xt", false)
assert(
  vim.wait(2000, function()
    return api.nvim_get_current_buf() == buf
      and vim.deep_equal(api.nvim_win_get_cursor(0), { 2, 4 })
  end),
  "expected the first byte after the emoji"
)
local trouble = require("trouble")
trouble.close("lsp_references")
-- Query from the first line so the definition survives the current-line filter.
api.nvim_win_set_cursor(0, { 1, 0 })
for _, mode in ipairs({ "lsp_definitions", "lsp_document_symbols" }) do
  trouble.open({ mode = mode, focus = true, auto_jump = false })
  local item = check_target(mode)
  assert(item.text:find("x unsaved", 1, true), "missing unsaved text in " .. mode)
  trouble.close(mode)
end
if vim.fn.has("win32") == 1 then
  -- Check drive and UNC spelling without contacting a network share.
  local snacks = require("trouble.sources.snacks")
  local function convert(file)
    return snacks.item({ cwd = "D:/other", file = file }).filename
  end
  assert(convert([[C:\$FORK_TAG\marker.txt]]) == "C:/$FORK_TAG/marker.txt")
  assert(convert([[\\server\share\$FORK_TAG\marker.txt]]) == "//server/share/$FORK_TAG/marker.txt")
end
vim.lsp.get_client_by_id(id):stop(true)
vim.cmd("tabclose!")
if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
vim.fn.delete(path)
vim.env.FORK_TAG = previous
