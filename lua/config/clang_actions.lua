-- Same public clangd extensions as nvim-lspconfig. Its commands capture the
-- last attached client and edit the current window when the reply arrives.
-- Instead, resolve a single live owner and retain the originating window.
local api = vim.api
local M = { header = "textDocument/switchSourceHeader", symbol = "textDocument/symbolInfo" }

function M.eligible(client, method, buf)
  if method == M.header or method == M.symbol then
    if
      client.name ~= "clangd"
      or not vim.tbl_contains(require("config.tool_intent").clangd_filetypes, vim.bo[buf].filetype)
    then
      return false
    end
  end
  return client:supports_method(method, buf)
end

local function show_header(uri)
  if type(uri) ~= "string" or not uri:match("^file://") then
    return vim.notify("clangd found no corresponding file")
  end
  local path = vim.uri_to_fname(uri)
  if vim.fn.filereadable(path) ~= 1 then return vim.notify("Corresponding file is unavailable") end
  -- Preserve a modified buffer, use a normal edit jump and treat the returned
  -- filename literally even when it contains Ex wildcards.
  local ok = pcall(
    api.nvim_cmd,
    { cmd = "edit", args = { path }, mods = { hide = true }, magic = { file = false } },
    {}
  )
  if not ok then vim.notify("Could not open the corresponding file", vim.log.levels.WARN) end
end

local function show_symbol(result)
  local symbol = type(result) == "table" and result[1]
  if type(symbol) ~= "table" or type(symbol.name) ~= "string" then
    return vim.notify("No clangd symbol at the cursor")
  end
  -- clangd returns JSON null (vim.NIL) for a global declaration.
  local lines = { "Name: " .. symbol.name }
  if type(symbol.containerName) == "string" and symbol.containerName ~= "" then
    table.insert(lines, "Container: " .. symbol.containerName)
  end
  vim.lsp.util.open_floating_preview(
    lines,
    "",
    { title = "Symbol Info", focusable = false, focus = false }
  )
end

local function cancel(action)
  if not action or not action.id then return end
  local owner = vim.lsp.get_client_by_id(action.client_id)
  -- A cancelled request stays in the table until its server replies.
  local request = owner and owner.requests[action.id]
  if request and request.type == "pending" and not owner:is_stopped() then
    owner:cancel_request(action.id)
  end
end

local latest
function M.detach(buf, id)
  if latest and latest.buf == buf and latest.client_id == id then
    local stale = latest
    latest = nil
    cancel(stale)
  end
end

function M.request(method)
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local clients = vim.lsp.get_clients({ bufnr = buf, name = "clangd" })
  local client = vim.iter(clients):find(function(c)
    return not c:is_stopped() and M.eligible(c, method, buf)
  end)
  if not client then return vim.notify("No attached clangd supports this action") end
  local cursor = api.nvim_win_get_cursor(win)
  local tick = api.nvim_buf_get_changedtick(buf)
  local params = method == M.symbol
      and vim.lsp.util.make_position_params(win, client.offset_encoding)
    or vim.lsp.util.make_text_document_params(buf)
  -- A rename can leave the buffer, changedtick and cursor intact.
  local uri = (params.textDocument or params).uri
  -- Both actions already share one display target. Invalidate the old
  -- response before cancellation, which can run LspRequest hooks inline.
  local previous, action = latest, { buf = buf, client_id = client.id }
  latest = action
  cancel(previous)
  if latest ~= action then return end
  local sent, id = client:request(method, params, function(err, result)
    if latest ~= action then return end
    latest = nil
    if
      win ~= api.nvim_get_current_win()
      or buf ~= api.nvim_get_current_buf()
      or client:is_stopped()
      or not client.attached_buffers[buf]
      or vim.uri.from_buf(buf) ~= uri
      or not M.eligible(client, method, buf)
      or api.nvim_buf_get_changedtick(buf) ~= tick
      or not vim.deep_equal(cursor, api.nvim_win_get_cursor(win))
    then
      return
    end
    if err then return vim.notify("clangd could not answer this request", vim.log.levels.WARN) end
    if method == M.symbol then
      show_symbol(result)
    else
      show_header(result)
    end
  end, buf)
  if not sent then
    if latest == action then latest = nil end
    return vim.notify("clangd is unavailable", vim.log.levels.WARN)
  end
  action.id = id
  -- A pending hook can start a newer action before request() returns its ID.
  if latest ~= action then cancel(action) end
end
return M
