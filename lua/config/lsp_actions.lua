-- Neovim 0.13's code_action() presents the menu itself and has no empty-result
-- callback. Keep Visual mode native. In Normal mode collect all clients before
-- deciding whether to widen the request, without probing any range twice.
local api, lsp = vim.api, vim.lsp
local method = "textDocument/codeAction"
local group = require("config.util").augroup("lsp_actions")
local latest

-- diagnostic.get({ lnum = row }) includes both endpoint rows. Only the
-- start row has a lower column bound. The end position is exclusive, except
-- that a zero-width hint belongs to its exact position. nil means whole line.
local function intersects(d, row, col)
  local point = d.lnum == d.end_lnum and d.col == d.end_col
  if not col then return d.lnum == row or row < d.end_lnum or d.end_col > 0 end
  return (d.lnum < row or d.col <= col)
    and (row < d.end_lnum or col < d.end_col or (point and col == d.col))
end

local function diagnostics(client, buf, row, col)
  -- Send each server only its own original LSP diagnostics, including opaque
  -- data that servers use to look up fixes. Pull providers can have distinct IDs.
  local namespace = lsp.diagnostic.get_namespace
  local namespaces = { [namespace(client.id)] = true }
  local function pull(provider)
    if provider then namespaces[namespace(client.id, true, provider.identifier)] = true end
  end
  pull(client.server_capabilities.diagnosticProvider)
  for _, reg in ipairs(client.registrations.diagnosticProvider or {}) do
    pull(reg.registerOptions)
  end

  local result = {}
  for ns in pairs(namespaces) do
    for _, d in ipairs(vim.diagnostic.get(buf, { lnum = row, namespace = ns })) do
      if d.user_data and d.user_data.lsp and intersects(d, row, col) then
        table.insert(result, d.user_data.lsp)
      end
    end
  end
  return result
end

-- Neovim keeps stopping clients attached until the transport exits. They
-- must no longer supply actions, including replies to an earlier resolve.
local function active(client, buf)
  return client.attached_buffers[buf] and not client:is_stopped()
end

local function execute(item, current)
  local client, action, ctx = item.client, item.action, item.ctx
  local function apply(a)
    if a.disabled then return vim.notify(a.disabled.reason, vim.log.levels.ERROR) end
    if a.edit then lsp.util.apply_workspace_edit(a.edit, client.offset_encoding) end
    if a.command then client:exec_cmd(type(a.command) == "string" and a or a.command, ctx) end
  end

  -- Plain Commands need no resolution. As in Neovim, keep a usable original
  -- edit or command if an optional resolve request fails.
  if
    action.disabled
    or type(action.command) == "string"
    or (action.edit and action.command)
    or not client:supports_method("codeAction/resolve", ctx.bufnr)
  then
    return apply(action)
  end
  local function resolved_action(err, resolved)
    if not current() or not active(client, ctx.bufnr) then return end
    if err and not (action.edit or action.command) then
      vim.notify(err.message, vim.log.levels.ERROR)
    else
      apply(resolved or action)
    end
  end
  if not client:request("codeAction/resolve", action, resolved_action, ctx.bufnr) then
    resolved_action({ message = client.name .. ": cannot resolve code action" })
  end
end

local function unwatch()
  if latest and latest.watch then
    pcall(api.nvim_del_autocmd, latest.watch)
    latest.watch = nil
  end
end

-- buf_request_all counts attached clients when the first reply arrives.
-- A failed send or a silent detach can leave a healthy peer's fixes waiting
-- forever. Track the requests Neovim actually sent, including inline replies.
local function collect(buf, clients, params, ready)
  local invocation, results, sent = latest, {}
  local function check()
    if not sent or latest ~= invocation then return end
    for _, client in ipairs(clients) do
      if active(client, buf) and not results[client.id] then
        if sent[client.id] then return end
        results[client.id] = { err = { message = client.name .. ": code action request failed" } }
      end
    end
    sent = nil
    unwatch()
    ready(results)
  end
  sent = lsp.buf_request(buf, method, params, function(err, result, ctx)
    results[ctx.client_id] = { err = err, result = result, context = ctx }
    check()
  end)
  check()
  if sent and latest == invocation and api.nvim_buf_is_loaded(buf) then
    -- LspDetach fires before the client leaves attached_buffers.
    invocation.watch = api.nvim_create_autocmd("LspDetach", {
      group = group,
      buf = buf,
      callback = vim.schedule_wrap(check),
    })
  end
end

return function()
  local buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
  local uri = vim.uri.from_buf(buf)
  local pos, tick = api.nvim_win_get_cursor(win), api.nvim_buf_get_changedtick(buf)
  local row, col = pos[1] - 1, pos[2]
  local line = api.nvim_get_current_line()
  -- Even at the same cursor position, a new invocation supersedes old replies.
  unwatch()
  local invocation = {}
  latest = invocation
  local function current()
    return latest == invocation
      and api.nvim_buf_is_loaded(buf)
      and api.nvim_buf_get_changedtick(buf) == tick
      and vim.uri.from_buf(buf) == uri
  end

  local function request(wide, disabled)
    local clients = lsp.get_clients({ bufnr = buf, method = method })
    if #clients == 0 then return lsp.buf.code_action() end
    if not vim.iter(clients):any(function(c)
      return active(c, buf)
    end) then return end
    collect(buf, clients, function(client)
      local params = lsp.util.make_range_params(win, client.offset_encoding)
      if wide then
        params.range = vim.range(buf, row, 0, row, #line):to_lsp(client.offset_encoding)
      end
      params.context = {
        triggerKind = lsp.protocol.CodeActionTriggerKind.Invoked,
        diagnostics = diagnostics(client, buf, row, not wide and col),
      }
      return params
    end, function(results)
      if
        not current()
        or api.nvim_get_current_win() ~= win
        or api.nvim_get_current_buf() ~= buf
        or not vim.deep_equal(api.nvim_win_get_cursor(win), pos)
      then
        return
      end
      local items, failure, available, answered = {}, nil, false, false
      for _, client in ipairs(clients) do
        local reply = results[client.id]
        if reply and active(client, buf) then
          answered = true
          failure = failure or reply.err
          for _, action in ipairs(reply.result or {}) do
            if not action.disabled then available = true end
            table.insert(items, { client = client, action = action, ctx = reply.context })
          end
        end
      end
      if not answered then return end
      if not available and not wide and not failure and #line > 0 then
        return request(true, items)
      end
      -- Preserve disabled reasons if widening found nothing to offer.
      if #items == 0 and disabled then items = disabled end
      if #items == 0 then
        if failure then return vim.notify(failure.message, vim.log.levels.ERROR) end
        return vim.notify("No code actions available", vim.log.levels.INFO)
      end
      vim.ui.select(items, {
        prompt = "Code actions:",
        kind = "codeaction",
        format_item = function(item)
          local title = item.action.title:gsub("\r?\n", "\\n")
          if item.action.disabled then title = title .. " (disabled)" end
          return #clients > 1 and (title .. " [" .. item.client.name .. "]") or title
        end,
      }, function(item)
        if item and current() and active(item.client, buf) then execute(item, current) end
      end)
    end)
  end
  request(false)
end
