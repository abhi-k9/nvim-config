-- Same public clangd extensions as nvim-lspconfig. Its commands capture the
-- last attached client and edit the current window when the reply arrives.
-- Instead, resolve a single live owner and retain the originating window.
local api = vim.api
local M = { header = "textDocument/switchSourceHeader" }

function M.eligible(client, method, buf)
  if method == M.header then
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

local latest = {}
function M.request(method)
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local clients = vim.lsp.get_clients({ bufnr = buf, name = "clangd" })
  local client = vim.iter(clients):find(function(c)
    return M.eligible(c, method, buf)
  end)
  if not client then return vim.notify("No attached clangd supports this action") end
  local cursor = api.nvim_win_get_cursor(win)
  local tick = api.nvim_buf_get_changedtick(buf)
  local params = vim.lsp.util.make_text_document_params(buf)
  latest = params
  local sent = client:request(method, params, function(err, result)
    if
      latest ~= params
      or win ~= api.nvim_get_current_win()
      or buf ~= api.nvim_get_current_buf()
      or not client.attached_buffers[buf]
      or not M.eligible(client, method, buf)
      or api.nvim_buf_get_changedtick(buf) ~= tick
      or not vim.deep_equal(cursor, api.nvim_win_get_cursor(win))
    then
      return
    end
    if err then return vim.notify("clangd could not answer this request", vim.log.levels.WARN) end
    show_header(result)
  end, buf)
  if not sent then vim.notify("clangd is unavailable", vim.log.levels.WARN) end
end
return M
