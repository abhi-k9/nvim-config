-- Run under the host spec and the attached native UI. Only the transport is
-- synthetic. Neovim negotiates offsets, attaches and installs the real gr map.
local api = vim.api
local path = vim.fn.tempname() .. " é % #.txt"
vim.fn.writefile({ "origin", "disk" }, path)
vim.cmd("tabnew")
vim.cmd.edit({ args = { path }, magic = { file = false } })
local buf = api.nvim_get_current_buf()
api.nvim_buf_set_lines(buf, 1, 2, false, { "🙂x unsaved" })

local function server(dispatch)
  local stopped, id = false, 0
  return {
    request = function(method, params, reply)
      id = id + 1
      local result
      if method == "initialize" then
        result = { capabilities = { referencesProvider = true, positionEncoding = "utf-16" } }
      elseif method == "textDocument/references" then
        result = {
          {
            uri = params.textDocument.uri,
            range = { start = { line = 1, character = 2 }, ["end"] = { line = 1, character = 3 } },
          },
        }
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
vim.cmd.normal("gr")
local item
assert(
  vim.wait(3000, function()
    if vim.bo.filetype ~= "trouble" then return false end
    local items = require("trouble").get_items("lsp_references")
    if #items == 1 then item = items[1] end
    return item ~= nil
  end),
  "gr did not focus the single reference"
)
assert(item.buf == buf and item.text == "🙂x unsaved", "reference missed the modified buffer")
vim.cmd.normal("G")
api.nvim_feedkeys(vim.keycode("<CR>"), "xt", false)
assert(
  vim.wait(2000, function()
    return api.nvim_get_current_buf() == buf
      and vim.deep_equal(api.nvim_win_get_cursor(0), { 2, 4 })
  end),
  "expected the first byte after the emoji"
)
require("trouble").close("lsp_references")
vim.lsp.get_client_by_id(id):stop(true)
vim.cmd("tabclose!")
if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
vim.fn.delete(path)
