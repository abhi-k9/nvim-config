-- A server can register and withdraw a feature without attaching again.
-- Track one set of temporary mappings per buffer, shared by all its clients.
local M = {}
local methods = vim.lsp.protocol.Methods
local bindings = {}
local hl_group = vim.api.nvim_create_augroup("user_lsp_highlight", { clear = false })

local function supported_elsewhere(buf, method, except)
  for _, c in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
    if c.id ~= except and c:supports_method(method, buf) then return true end
  end
  return false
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

  vim.api.nvim_create_autocmd("LspDetach", {
    group = hl_group,
    buf = buf,
    callback = function(ev)
      highlights(
        buf,
        supported_elsewhere(buf, methods.textDocument_documentHighlight, ev.data.client_id)
      )
    end,
  })
end

local function capabilities(buf, client, changed)
  local owner = bindings[buf]
  local k = owner.set
  local function supported(method)
    return (not changed or changed[method]) and client:supports_method(method, buf)
  end

  -- A re-registration may narrow a document selector. Check every affected
  -- buffer against the final capabilities before removing or installing maps.
  if changed then
    owner.release(function(method)
      return not method
        or not changed[method]
        or supported(method)
        or supported_elsewhere(buf, method, client.id)
    end)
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

  -- Document colors: servers such as cssls report color values and
  -- Neovim highlights them (on by default). <leader>lc toggles it
  -- for this buffer.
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
    highlights(buf, supported_elsewhere(buf, highlight, client.id))
  end
end

local watched = {
  [methods.textDocument_inlayHint] = true,
  [methods.textDocument_linkedEditingRange] = true,
  [methods.textDocument_documentColor] = true,
  [methods.textDocument_documentHighlight] = true,
}

-- Follow :help LspAttach. Let Neovim update its registry first and preserve
-- the underlying response. Install once so setup never chains itself.
local function listen(method)
  local handler = vim.lsp.handlers[method]
  vim.lsp.handlers[method] = function(err, params, ctx, ...)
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
  local attach_group = vim.api.nvim_create_augroup("user_lsp_attach", { clear = true })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = attach_group,
    callback = function(ev)
      bindings[ev.buf] = nil
    end,
  })
  vim.api.nvim_create_autocmd("LspDetach", {
    group = attach_group,
    callback = function(ev)
      local owned = bindings[ev.buf]
      if not owned then return end
      local remaining = vim.tbl_filter(function(c)
        return c.id ~= ev.data.client_id
      end, vim.lsp.get_clients({ bufnr = ev.buf }))
      owned.release(function(method)
        return vim.iter(remaining):any(function(c)
          return not method or c:supports_method(method, ev.buf)
        end)
      end)
      if #remaining == 0 then bindings[ev.buf] = nil end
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
      -- Virtual buffers (diffview://, fugitive://, oil://, …) carry a
      -- real filetype, so vim.lsp.enable attaches servers to them — but
      -- servers only understand file:// URIs. Opening a C++ diff made
      -- clangd reject every request ("clangd only supports 'file' URI
      -- scheme"), shown as an error per request. The pre-read large-file
      -- policy normally blocks attachment before didOpen. Keep this
      -- fallback for integrations that bypass the standard LSP entry points.
      if
        vim.b[buf].big_file
        or vim.bo[buf].buftype ~= ""
        or (vim.api.nvim_buf_get_name(buf) ~= "" and not require("config.util").is_file_buffer(buf))
      then
        vim.schedule(function()
          pcall(vim.lsp.buf_detach_client, buf, ev.data.client_id)
        end)
        return
      end
      local owned = bindings[buf] or require("config.mapping_owner").new(buf, { prefix = "LSP: " })
      bindings[buf] = owned
      local k = owned.set

      -- Python runs TWO servers on the same buffer: pyright (types +
      -- completion + hover) and ruff (lint diagnostics + import sorting).
      -- ruff also advertises a hover provider, but its hover is thin next
      -- to pyright's, and with two hover-capable clients `K` would open a
      -- multi-client picker or merge both. Silence ruff's hover so pyright
      -- is the single, authoritative hover source. (Guarded by name so this
      -- only touches ruff; every other server keeps its hover.)
      if client.name == "ruff" and not require("config.tool_intent").python_policy().ruff_hover then
        client.server_capabilities.hoverProvider = false
      end

    -- stylua: ignore start
    k("n", "gd", vim.lsp.buf.definition,      "Definition")
    k("n", "gD", vim.lsp.buf.declaration,     "Declaration")
      -- stylua: ignore end
      -- `gr` opens references in the Trouble panel rather than dumping them
      -- into the quickfix list (what bare vim.lsp.buf.references does). The
      -- panel is navigable, previews inline, and shares the <leader>x list
      -- family's UX. `toggle` means a second `gr` closes it. `gd`/`gD`/`gI`/
      -- `gy` stay as DIRECT jumps on purpose — for a single destination,
      -- jumping straight there beats opening a list; `gr` is the one that
      -- is genuinely many-valued, so it's the one worth routing to Trouble.
      -- The <cmd>Trouble ...> form lazy-loads trouble.nvim on first use
      -- (its spec triggers on the Trouble command), so this stays cheap.
      -- <leader>xl (trouble.lua) remains the broader refs/defs/impl view.
      k("n", "gr", "<cmd>Trouble lsp_references toggle focus=true<cr>", "References (Trouble)")
    -- stylua: ignore start
    -- gI, not gi: Vim's built-in `gi` (resume insert where you last
    -- left it) is too useful to shadow in every LSP buffer.
    k("n", "gI", vim.lsp.buf.implementation,  "Implementation")
    k("n", "gy", vim.lsp.buf.type_definition, "Type definition")
      -- stylua: ignore end
      -- NO `K` mapping here, deliberately. nvim-ufo (folding.lua)
      -- owns the global `K`: peek the fold under the cursor, fall
      -- through to vim.lsp.buf.hover() otherwise. A buffer-local
      -- `K` → hover here would shadow that global map in every
      -- LSP-attached buffer — i.e. exactly the buffers that have
      -- folds — making the peek feature unreachable.
      --
      -- Signature help on <leader>lk (normal mode), not <C-k>: <C-k> is
      -- the global window-up key (keymaps.lua) and a buffer-local one
      -- would shadow it in every LSP-attached buffer. Insert mode needs
      -- no binding: blink.cmp auto-shows the signature popup while you
      -- type arguments (signature = { enabled = true } in completion.lua).
      -- Insert <C-k> stays Vim's i_CTRL-K digraph key: completion.lua
      -- removes blink's preset <C-k>, and keymaps.lua's insert <C-s>
      -- replaces Neovim's default i_CTRL-S signature help.
      k("n", "<leader>lk", vim.lsp.buf.signature_help, "Signature help")
      k("n", "<leader>lr", vim.lsp.buf.rename, "Rename")
      -- "x", not "v": "v" also covers SELECT mode, where a <leader>
      -- (<Space>) map makes typing a space inside a snippet placeholder
      -- wait for timeoutlen. Same rule as keymaps.lua's visual maps.
      k({ "n", "x" }, "<leader>la", vim.lsp.buf.code_action, "Code action")
      k("n", "<leader>lf", function()
        require("config.lsp_format").format(buf)
      end, "Format")

      capabilities(buf, client)
    end,
  })
end

return M
