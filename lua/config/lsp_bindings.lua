-- lua/plugins/lsp.lua calls setup() to track each buffer's LSP clients.
-- Clients can register or withdraw features after attaching. Share mappings
-- across clients and remove them only when support ends.
local M = {}
local util = require("config.util")
local clang = require("config.clang_actions")
local methods = vim.lsp.protocol.Methods
local bindings = {}
-- Highlight handlers are per buffer. Reloading setup must keep other clients intact.
local hl_group = vim.api.nvim_create_augroup("user_lsp_highlight", { clear = false })

-- LspDetach still lists the departing client. Share one inventory across
-- all decisions for this buffer and event, including background buffers.
-- General mappings have no method and survive while any peer remains.
---@return fun(method?: string): boolean
local function peer_support(buf, except)
  local clients
  return function(method)
    clients = clients or vim.lsp.get_clients({ bufnr = buf })
    for _, client in ipairs(clients) do
      if client.id ~= except and (not method or clang.eligible(client, method, buf)) then
        return true
      end
    end
    return false
  end
end

local function highlights(buf, enable)
  local active = #vim.api.nvim_get_autocmds({ group = hl_group, buf = buf, event = "CursorHold" })
    > 0
  if enable == active then return end
  if not enable then
    -- Detachment and dynamic changes also affect background buffers.
    vim.lsp.util.buf_clear_references(buf)
    vim.api.nvim_clear_autocmds({ group = hl_group, buf = buf })
    return
  end
  vim.api.nvim_create_autocmd({ "CursorHold", "CursorHoldI" }, {
    group = hl_group,
    buf = buf,
    callback = vim.lsp.buf.document_highlight,
  })
  vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
    group = hl_group,
    buf = buf,
    callback = vim.lsp.buf.clear_references,
  })
end

local function capabilities(buf, client, changed)
  local owner = bindings[buf]
  local k = owner.set
  local function supported(method)
    return (not changed or changed[method]) and clang.eligible(client, method, buf)
  end

  -- A re-registration may narrow a document selector. Check every affected
  -- buffer against the final capabilities before removing or installing maps.
  local supported_elsewhere = changed and peer_support(buf, client.id)
  if changed then
    owner.release(function(method)
      return not method or not changed[method] or supported(method) or supported_elsewhere(method)
    end)
  end

  if supported(clang.header) then
    k("n", "<leader>ch", function()
      clang.request(clang.header)
    end, "Switch source and header", clang.header)
  end

  if supported(clang.symbol) then
    k("n", "<leader>lS", function()
      clang.request(clang.symbol)
    end, "Clangd symbol information", clang.symbol)
  end

  -- Toggle hints only in this buffer. Remember the preference for
  -- future attachments without changing other open buffers.
  if supported(methods.textDocument_inlayHint) then
    if vim.g.user_inlay_hints_enabled == nil then vim.g.user_inlay_hints_enabled = true end
    local added = k("n", "<leader>lh", function()
      local on = vim.lsp.inlay_hint.is_enabled({ bufnr = buf })
      vim.lsp.inlay_hint.enable(not on, { bufnr = buf })
      vim.g.user_inlay_hints_enabled = not on
    end, "Toggle inlay hints", methods.textDocument_inlayHint)
    if added then vim.lsp.inlay_hint.enable(vim.g.user_inlay_hints_enabled, { bufnr = buf }) end
  end

  -- Linked editing keeps matching tags in sync. This toggle applies
  -- to all supporting clients, including those that attach later.
  if supported(methods.textDocument_linkedEditingRange) then
    if vim.g.user_linked_editing == nil then vim.g.user_linked_editing = true end
    vim.lsp.linked_editing_range.enable(vim.g.user_linked_editing, { client_id = client.id })
    k("n", "<leader>lt", function()
      local on = not vim.g.user_linked_editing
      vim.g.user_linked_editing = on
      for _, c in ipairs(vim.lsp.get_clients()) do
        -- A dynamic registration may match a different buffer
        -- from the one containing this keymap. Toggle each
        -- supporting client once using its own attached buffers.
        for attached_buf in pairs(c.attached_buffers) do
          if c:supports_method(methods.textDocument_linkedEditingRange, attached_buf) then
            vim.lsp.linked_editing_range.enable(on, { client_id = c.id })
            break
          end
        end
      end
      vim.notify("Linked tag editing " .. (on and "ON" or "OFF"))
    end, "Toggle linked tag editing", methods.textDocument_linkedEditingRange)
  end

  -- <leader>lc toggles color previews in this buffer for servers
  -- that support textDocument/documentColor, such as cssls.
  if supported(methods.textDocument_documentColor) then
    k("n", "<leader>lc", function()
      local on = vim.lsp.document_color.is_enabled({ bufnr = buf })
      vim.lsp.document_color.enable(not on, { bufnr = buf })
    end, "Toggle color swatches", methods.textDocument_documentColor)
  end

  local highlight = methods.textDocument_documentHighlight
  if supported(highlight) then
    highlights(buf, true)
  elseif changed and changed[highlight] then
    highlights(buf, supported_elsewhere(highlight))
  end
end

local watched = {
  [clang.header] = true,
  [clang.symbol] = true,
  [methods.textDocument_inlayHint] = true,
  [methods.textDocument_linkedEditingRange] = true,
  [methods.textDocument_documentColor] = true,
  [methods.textDocument_documentHighlight] = true,
}

-- Let Neovim update the capability registry before refreshing bindings.
-- Wrap each handler once, outside setup(), and return the original result.
local function listen(method)
  local handler = vim.lsp.handlers[method]
  vim.lsp.handlers[method] = function(err, params, ctx, ...) -- luacheck: ignore 122
    local result, failure = handler(err, params, ctx, ...)
    if err or failure then return result, failure end
    local changed = {}
    -- "unregisterations" is the spelling in the LSP wire protocol.
    for _, reg in ipairs(params.registrations or params.unregisterations or {}) do
      if watched[reg.method] then changed[reg.method] = true end
    end
    local client = next(changed) and vim.lsp.get_client_by_id(ctx.client_id)
    if client then
      for buf in pairs(client.attached_buffers) do
        if bindings[buf] and vim.api.nvim_buf_is_loaded(buf) then
          capabilities(buf, client, changed)
        end
      end
    end
    return result, failure
  end
end
listen("client/registerCapability")
listen("client/unregisterCapability")

function M.setup()
  local attach_group = util.augroup("lsp_attach")
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = attach_group,
    callback = function(ev)
      bindings[ev.buf] = nil
    end,
  })
  vim.api.nvim_create_autocmd("LspDetach", {
    group = attach_group,
    callback = function(ev)
      clang.detach(ev.buf, ev.data.client_id)
      local owned = bindings[ev.buf]
      if not owned then return end
      local supported = peer_support(ev.buf, ev.data.client_id)
      owned.release(supported)
      if not supported(methods.textDocument_documentHighlight) then highlights(ev.buf, false) end
      if not supported() then bindings[ev.buf] = nil end
    end,
  })
  vim.api.nvim_create_autocmd("LspAttach", {
    group = attach_group,
    callback = function(ev)
      local buf = ev.buf
      -- A previous attach handler may already have stopped the client.
      -- In that case there will be no later detach to restore user maps.
      local client = vim.lsp.get_client_by_id(ev.data.client_id)
      if not client then return end
      -- Provider buffers can have real filetypes, but servers like clangd
      -- reject their URIs. Also catch large-file attaches that bypassed
      -- the pre-read guard. Never reject a later, eligible reattachment.
      if not util.is_tooling_buffer(buf) then
        vim.schedule(function()
          if
            vim.api.nvim_buf_is_loaded(buf)
            and client.attached_buffers[buf]
            and not util.is_tooling_buffer(buf)
          then
            vim.lsp.buf_detach_client(buf, client.id)
          end
        end)
        return
      end
      local owned = bindings[buf] or require("config.mapping_owner").new(buf, { prefix = "LSP: " })
      bindings[buf] = owned
      local k = owned.set

      -- By default, prefer Pyright hover when available. Ruff-only setups
      -- keep hover. lsp.python.ruff_hover can override that choice.
      if client.name == "ruff" and not require("config.tool_intent").python_policy().ruff_hover then
        client.server_capabilities.hoverProvider = false
      end

      k("n", "gd", vim.lsp.buf.definition, "Definition")
      k("n", "gD", vim.lsp.buf.declaration, "Declaration")
      -- Lazy registers :Trouble before the plugin loads. Resolve it at
      -- invocation so disabling the panel leaves references usable.
      k("n", "gr", function()
        if vim.fn.exists(":Trouble") == 2 then
          vim.cmd("Trouble lsp_references toggle focus=true")
        else
          vim.lsp.buf.references()
        end
      end, "References (Trouble or native)")
      -- Capital I preserves native gi (resume Insert at the last edit).
      k("n", "gI", vim.lsp.buf.implementation, "Implementation")
      k("n", "gy", vim.lsp.buf.type_definition, "Type definition")

      -- Leave K to the global fold preview and hover fallback. Ctrl-k
      -- moves up a window in Normal mode and starts a digraph in Insert.
      -- Blink shows signature help automatically while typing arguments.
      k("n", "<leader>lk", vim.lsp.buf.signature_help, "Signature help")
      k("n", "<leader>lr", vim.lsp.buf.rename, "Rename")
      -- Mode "x" keeps Space available in Select mode. A leader map
      -- there would delay typing into a selected snippet placeholder.
      k("n", "<leader>la", function()
        require("config.lsp_actions")()
      end, "Code action (cursor, then line)")
      k("x", "<leader>la", vim.lsp.buf.code_action, "Code action (selection)")
      k("n", "<leader>lf", function()
        require("config.lsp_format").format(buf)
      end, "Format")

      capabilities(buf, client)
    end,
  })
end

return M
