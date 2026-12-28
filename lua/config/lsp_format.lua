-- <leader>lf asks each attached formatting server in sequence. Only the
-- latest request for a buffer can apply edits, and each reply must match the
-- buffer's URI and change counter. See lua/plugins/formatting.lua for Conform.
local M = {}
local pending = {}
local method = "textDocument/formatting"

function M.clients(buf)
  return vim.lsp.get_clients({ bufnr = buf, method = method })
end

function M.cancel(buf)
  if pending[buf] then pending[buf].cancel() end
end

local function attached(client, buf)
  return not client:is_stopped() and client.attached_buffers[buf]
end

function M.format(buf, opts)
  opts = opts or {}
  if not buf or buf == 0 then buf = vim.api.nvim_get_current_buf() end
  local state = {}
  local function finish(message, replacement)
    if pending[buf] ~= state then return end
    -- Invalidate first because cancel_request may deliver a reply immediately.
    pending[buf] = replacement
    if state.timer and not state.timer:is_closing() then
      state.timer:stop()
      state.timer:close()
    end
    if state.autocmd then pcall(vim.api.nvim_del_autocmd, state.autocmd) end
    if state.client and state.request_id then
      pcall(state.client.cancel_request, state.client, state.request_id)
    end
    if message then vim.notify("[LSP] " .. message, vim.log.levels.WARN) end
  end
  state.cancel = finish
  -- Publish this call before cancelling the old request. A synchronous
  -- LspRequest cancellation hook may start (and even finish) a newer format.
  if pending[buf] then
    pending[buf].cancel(nil, state)
    if pending[buf] ~= state then return end
  else
    pending[buf] = state
  end
  if not vim.api.nvim_buf_is_loaded(buf) then return finish() end
  local clients = M.clients(buf)
  if #clients == 0 then
    vim.notify("[LSP] No formatting server attached. Use :checkhealth vim.lsp or :ConformInfo.")
    return finish()
  end

  state.tick, state.uri = vim.api.nvim_buf_get_changedtick(buf), vim.uri.from_buf(buf)
  state.autocmd = vim.api.nvim_create_autocmd(
    { "BufWritePre", "BufUnload", "BufWipeout", "BufFilePost", "LspDetach" },
    {
      buf = buf,
      callback = function(ev)
        if ev.event ~= "LspDetach" or (state.client and ev.data.client_id == state.client.id) then
          finish()
        end
      end,
    }
  )
  state.timer = vim.defer_fn(function()
    finish("Formatting timed out")
  end, opts.timeout_ms or 5000)

  local function unchanged()
    return vim.api.nvim_buf_is_loaded(buf)
      and vim.uri.from_buf(buf) == state.uri
      and vim.api.nvim_buf_get_changedtick(buf) == state.tick
  end
  local function next_client(index)
    if pending[buf] ~= state then return end
    if not unchanged() then return finish("Formatting discarded: buffer changed") end
    local client = clients[index]
    if not client then return finish() end
    if not attached(client, buf) or not client:supports_method(method, buf) then
      return next_client(index + 1)
    end
    -- Build parameters for the target buffer again for each server. The user
    -- can switch buffers while an earlier server's request is outstanding.
    local params = {
      textDocument = { uri = state.uri },
      options = {
        tabSize = vim.lsp.util.get_effective_tabstop(buf),
        insertSpaces = vim.bo[buf].expandtab,
      },
    }
    state.client, state.request_id = client, nil
    local responded = false
    local ok, id = client:request(method, params, function(err, edits)
      responded = true
      if pending[buf] ~= state then return end
      state.client, state.request_id = nil, nil
      if not unchanged() then return finish("Formatting discarded: buffer changed") end
      -- Shutdown and capability withdrawal can both precede detach.
      if not attached(client, buf) then return finish() end
      if not client:supports_method(method, buf) then return next_client(index + 1) end
      if err then return finish(client.name .. ": " .. (err.message or tostring(err))) end
      if edits and edits ~= vim.NIL then
        local applied, apply_err =
          pcall(vim.lsp.util.apply_text_edits, edits, buf, client.offset_encoding)
        if not applied then return finish(client.name .. ": " .. tostring(apply_err)) end
      end
      if pending[buf] ~= state then return end
      state.tick = vim.api.nvim_buf_get_changedtick(buf)
      next_client(index + 1)
    end, buf)
    -- A local server can reply before request() returns, starting the next
    -- request. Only record the ID if this request still needs a reply. If
    -- an LspRequest hook already cancelled it, cancel the new ID as well.
    if not responded then
      if pending[buf] ~= state then
        if ok and id then pcall(client.cancel_request, client, id) end
      else
        if not ok then return finish(client.name .. ": format request failed") end
        state.request_id = id
        -- A non-nested hook may suppress BufFilePost/BufUnload, so check
        -- the buffer itself as well as the cancellation state.
        if not unchanged() then finish("Formatting discarded: buffer changed") end
      end
    end
  end
  next_client(1)
end

return M
