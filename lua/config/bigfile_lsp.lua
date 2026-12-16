-- config.autocmds.bigfile loads these guards on the first large file.
-- Neovim sends the file contents in didOpen before LspAttach, so detaching
-- there would be too late. Check the target buffer at each start or attach,
-- including reused clients and delayed callbacks from root discovery.
local start = vim.lsp.start
vim.lsp.start = function(config, opts)
  if (not opts or opts.attach ~= false) and vim.b[opts and opts.bufnr or 0].big_file then
    return nil
  end
  return start(config, opts)
end

local attach = vim.lsp.buf_attach_client
vim.lsp.buf_attach_client = function(buf, client)
  if vim.b[buf or 0].big_file then return false end
  return attach(buf, client)
end

local M = {}

function M.detach(buf)
  -- A previously small buffer can already have a client when :edit! reads
  -- new contents. Detach before the read can publish those changes.
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf, _uninitialized = true })) do
    vim.lsp.buf_detach_client(buf, client.id)
  end
end

return M
