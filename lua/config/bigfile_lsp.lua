-- Loaded once, on the first large file. Neovim sends didOpen before
-- LspAttach. Guard the shared entry points so explicit starts, reused clients,
-- and delayed root callbacks use the actual target buffer's current policy.
-- This leaves server-specific root discovery and filetype detection intact.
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
