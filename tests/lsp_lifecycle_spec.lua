local drain = dofile("tests/fixtures/drain.lua")
describe("LSP buffer and capability lifecycle", function()
  local original_client, original_detach, original_inlay, original_linked, original_clients
  local original_notify, old_buf, buffers, clients, detached, hints, linked

  local function buffer(name, filetype, buftype)
    local buf = vim.api.nvim_create_buf(true, false)
    buffers[#buffers + 1] = buf
    if name then vim.api.nvim_buf_set_name(buf, name) end
    vim.bo[buf].filetype = filetype or "lua"
    vim.bo[buf].buftype = buftype or ""
    return buf
  end

  local function client(caps)
    -- Let Neovim initialize its own dynamic capability registration and matching.
    -- These attach events need a client object, but no server process or messages.
    local result = assert(require("vim.lsp.client").create({
      name = "fixture-client",
      cmd = function()
        return {
          request = error,
          notify = error,
          is_closing = function()
            return false
          end,
          terminate = function() end,
        }
      end,
    }))
    result.server_capabilities = caps or {}
    clients[result.id] = result
    return result
  end

  local function start_attach(buf, c)
    c.attached_buffers[buf] = vim.bo[buf].filetype
    vim.api.nvim_exec_autocmds("LspAttach", {
      group = "user_lsp_attach",
      buf = buf,
      data = { client_id = c.id },
    })
  end

  local function attach(buf, c)
    start_attach(buf, c)
    -- Drain callbacks queued by LspAttach, including deferred detaches.
    drain()
  end

  local enabled_configs, previous_hints, previous_linked

  before_each(function()
    require("lazy").load({ plugins = { "mason-lspconfig.nvim" } })
    -- The full-config harness normally enables real installed servers.
    -- These lifecycle cases supply controlled clients, so do not race
    -- asynchronous server attachment against the event under examination.
    enabled_configs = vim.tbl_keys(vim.lsp._enabled_configs)
    vim.lsp.enable(enabled_configs, false)
    previous_hints, previous_linked = vim.g.user_inlay_hints_enabled, vim.g.user_linked_editing
    vim.g.user_inlay_hints_enabled, vim.g.user_linked_editing = nil, nil
    old_buf = vim.api.nvim_get_current_buf()
    buffers, clients, detached, hints, linked = {}, {}, {}, {}, {}
    original_client, original_detach = vim.lsp.get_client_by_id, vim.lsp.buf_detach_client
    original_inlay, original_linked = vim.lsp.inlay_hint.enable, vim.lsp.linked_editing_range.enable
    original_clients, original_notify = vim.lsp.get_clients, vim.notify
    vim.lsp.get_client_by_id = function(id)
      return clients[id] or original_client(id)
    end
    vim.lsp.buf_detach_client = function(buf, id)
      detached[#detached + 1] = { buf, id }
    end
    vim.lsp.inlay_hint.enable = function(on, filter)
      hints[#hints + 1] = { on, filter.bufnr }
    end
    vim.lsp.linked_editing_range.enable = function(on, filter)
      linked[#linked + 1] = { on, filter.client_id }
    end
    vim.notify = function() end
    dofile(vim.fn.getcwd() .. "/lua/plugins/lsp.lua")[1].config()
  end)

  after_each(function()
    vim.lsp.get_client_by_id, vim.lsp.buf_detach_client = original_client, original_detach
    vim.lsp.inlay_hint.enable, vim.lsp.linked_editing_range.enable = original_inlay, original_linked
    vim.lsp.get_clients, vim.notify = original_clients, original_notify
    if vim.api.nvim_buf_is_valid(old_buf) then vim.api.nvim_set_current_buf(old_buf) end
    for _, buf in ipairs(buffers) do
      if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_delete(buf, { force = true }) end
    end
    vim.g.user_inlay_hints_enabled, vim.g.user_linked_editing = previous_hints, previous_linked
    vim.lsp.enable(enabled_configs, true)
  end)

  it("leaves existing mappings alone when the attaching client is already gone", function()
    local buf = buffer()
    vim.keymap.set("n", "gd", "<Nop>", { buf = buf, desc = "Project definition" })
    vim.api.nvim_exec_autocmds("LspAttach", {
      group = "user_lsp_attach",
      buf = buf,
      data = { client_id = 999999 },
    })
    vim.api.nvim_buf_call(buf, function()
      assert.equals("Project definition", vim.fn.maparg("gd", "n", false, true).desc)
    end)
  end)

  it("detaches servers from named virtual nofile buffers before enabling features", function()
    local buf = buffer("fugitive:///audit/example.cpp", "cpp", "nofile")
    local c = client({ inlayHintProvider = true })
    attach(buf, c)
    assert.are.same({ { buf, c.id } }, detached)
    assert.are.same({}, hints)
  end)

  it("does not detach a new file attachment while rejecting an old virtual buffer", function()
    local buf = buffer("fixture:///preview.lua", "lua", "nofile")
    local c = client({ inlayHintProvider = true })
    start_attach(buf, c)
    -- Reuse the same buffer and client before the deferred rejection runs.
    c.attached_buffers[buf] = nil
    vim.api.nvim_buf_set_name(buf, vim.fn.tempname() .. ".lua")
    vim.bo[buf].buftype = ""
    attach(buf, c)
    assert.are.same({}, detached)
    assert.are.same({ { true, buf } }, hints)
  end)

  it("also excludes named special buffers whose names resemble regular file paths", function()
    local buf = buffer(vim.fn.tempname() .. ".lua", "lua", "prompt")
    local c = client()
    attach(buf, c)
    assert.are.same({ { buf, c.id } }, detached)
  end)

  it("keeps unnamed ordinary editing buffers eligible for language servers", function()
    local buf = buffer(nil, "lua")
    attach(buf, client({ inlayHintProvider = true }))
    assert.are.same({}, detached)
    assert.are.same({ { true, buf } }, hints)
  end)

  it(
    "tracks late registrations, narrowed selectors and unregistration without reattaching",
    function()
      local first = buffer(vim.fn.tempname() .. ".lua", "lua")
      local second = buffer(vim.fn.tempname() .. ".txt", "text")
      local c = client()
      local ctx = { client_id = c.id }
      local register = vim.lsp.handlers["client/registerCapability"]
      local unregister = vim.lsp.handlers["client/unregisterCapability"]
      vim.keymap.set("n", "<leader>lh", "gx", { buf = first, desc = "Previous" })
      attach(first, c)
      attach(second, c)
      local function desc(buf)
        return vim.api.nvim_buf_call(buf, function()
          return vim.fn.maparg("<leader>lh", "n", false, true).desc
        end)
      end
      local function change(lang)
        local reg = {
          id = "hints",
          method = "textDocument/inlayHint",
          registerOptions = { documentSelector = { { language = lang } } },
        }
        local result, err = register(nil, { registrations = { reg } }, ctx)
        assert.equals(vim.NIL, result)
        assert.is_nil(err)
      end
      change("lua")
      assert.equals("LSP: Toggle inlay hints", desc(first))
      assert.is_nil(desc(second))
      require("config.lsp_bindings").setup()
      assert.equals(register, vim.lsp.handlers["client/registerCapability"])
      change("text")
      assert.equals("Previous", desc(first))
      assert.equals("LSP: Toggle inlay hints", desc(second))
      unregister(
        nil,
        { unregisterations = { { id = "hints", method = "textDocument/inlayHint" } } },
        ctx
      )
      assert.is_nil(desc(second))
      assert.same({ { true, first }, { true, second } }, hints)
    end
  )

  it("reconciles late color, linked editing and highlight support independently", function()
    local buf = buffer(vim.fn.tempname() .. ".html", "html")
    local c = client()
    -- These two capabilities are opt-in for clients in Neovim 0.13.
    c.capabilities.textDocument.linkedEditingRange.dynamicRegistration = true
    c.capabilities.textDocument.documentHighlight.dynamicRegistration = true
    local ctx = { client_id = c.id }
    attach(buf, c)
    local function registration(feature)
      return {
        id = feature,
        method = "textDocument/" .. feature,
        registerOptions = { documentSelector = { { language = "html" } } },
      }
    end
    local color = registration("documentColor")
    local tags = registration("linkedEditingRange")
    local highlight = registration("documentHighlight")
    local function holds()
      return #vim.api.nvim_get_autocmds({
        group = "user_lsp_highlight",
        buf = buf,
        event = "CursorHold",
      })
    end
    local function local_map(key)
      return vim.api.nvim_buf_call(buf, function()
        return vim.fn.maparg("<leader>" .. key, "n", false, true).buffer == 1
      end)
    end
    assert.equals(0, holds())
    for _ = 1, 2 do
      vim.lsp.handlers["client/registerCapability"](
        nil,
        { registrations = { color, tags, highlight } },
        ctx
      )
      assert.is_true(local_map("lc"))
      assert.is_true(local_map("lt"))
      assert.equals(1, holds())
    end
    vim.lsp.handlers["client/unregisterCapability"](
      nil,
      { unregisterations = { tags, highlight } },
      ctx
    )
    assert.equals(0, holds())
    assert.is_false(local_map("lt"))
    assert.is_true(local_map("lc"))
    vim.lsp.handlers["client/unregisterCapability"](nil, { unregisterations = { color } }, ctx)
    assert.is_false(local_map("lc"))
  end)

  it("keeps dynamic mapping ownership until the last supporting client leaves", function()
    local buf = buffer(vim.fn.tempname() .. ".lua", "lua")
    local a, b = client(), client()
    vim.lsp.get_clients = function()
      return { a, b }
    end
    local reg = {
      id = "hints",
      method = "textDocument/inlayHint",
      registerOptions = { documentSelector = { { language = "lua" } } },
    }
    for _, c in ipairs({ a, b }) do
      attach(buf, c)
      vim.lsp.handlers["client/registerCapability"](
        nil,
        { registrations = { reg } },
        { client_id = c.id }
      )
    end
    vim.api.nvim_set_current_buf(buf)
    vim.lsp.handlers["client/unregisterCapability"](
      nil,
      { unregisterations = { reg } },
      { client_id = a.id }
    )
    assert.equals("LSP: Toggle inlay hints", vim.fn.maparg("<leader>lh", "n", false, true).desc)
    vim.keymap.set("n", "<leader>lh", "gx", { buf = buf, desc = "Manual" })
    vim.lsp.handlers["client/unregisterCapability"](
      nil,
      { unregisterations = { reg } },
      { client_id = b.id }
    )
    assert.equals("Manual", vim.fn.maparg("<leader>lh", "n", false, true).desc)
  end)

  it("checks dynamic capabilities against the attaching background buffer", function()
    local target = buffer(vim.fn.tempname() .. ".lua", "lua")
    local other = buffer(vim.fn.tempname() .. ".txt", "text")
    vim.api.nvim_set_current_buf(other)
    local c = client()
    c:_register_dynamic({
      {
        id = "lua-hints",
        method = "textDocument/inlayHint",
        registerOptions = { documentSelector = { { language = "lua", scheme = "file" } } },
      },
    })
    assert.is_true(c:supports_method("textDocument/inlayHint", target))
    assert.is_false(c:supports_method("textDocument/inlayHint", other))
    attach(target, c)
    assert.are.same({ { true, target } }, hints)
  end)

  it(
    "retains highlights when a background buffer still has a dynamically capable client",
    function()
      local target = buffer(vim.fn.tempname() .. ".lua", "lua")
      local other = buffer(vim.fn.tempname() .. ".txt", "text")
      local leaving = client({ documentHighlightProvider = true })
      attach(target, leaving)
      local remaining = client()
      remaining.capabilities.textDocument.documentHighlight.dynamicRegistration = true
      remaining:_register_dynamic({
        {
          id = "lua-highlights",
          method = "textDocument/documentHighlight",
          registerOptions = { documentSelector = { { language = "lua" } } },
        },
      })
      remaining.attached_buffers[target] = "lua"
      vim.lsp.get_clients = function()
        return { remaining }
      end
      vim.api.nvim_set_current_buf(other)
      vim.api.nvim_exec_autocmds("LspDetach", {
        buf = target,
        data = { client_id = leaving.id },
      })
      assert.equals(1, #vim.api.nvim_get_autocmds({
        group = "user_lsp_highlight",
        buf = target,
        event = "CursorHold",
      }))
    end
  )

  it("removes all highlight listeners only from the final detaching buffer", function()
    local first, second = buffer(nil), buffer(nil)
    local c = client({ documentHighlightProvider = true })
    attach(first, c)
    attach(second, c)
    vim.api.nvim_set_current_buf(second)
    local function marks(buf)
      local highlights = vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, {
        type = "highlight",
        details = true,
      })
      return #vim.tbl_filter(function(mark)
        return mark[4].hl_group == "LspReferenceText"
      end, highlights)
    end
    for _, buf in ipairs({ first, second }) do
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "name" })
      vim.lsp.util.buf_highlight_references(buf, {
        { range = { start = { line = 0, character = 0 }, ["end"] = { line = 0, character = 4 } } },
      }, "utf-8")
      assert.equals(1, marks(buf))
    end
    vim.lsp.get_clients = function()
      return { c }
    end
    vim.api.nvim_exec_autocmds("LspDetach", {
      buf = first,
      data = { client_id = c.id },
    })
    assert.equals(0, marks(first))
    assert.equals(1, marks(second))
    assert.equals(0, #vim.api.nvim_get_autocmds({ group = "user_lsp_highlight", buf = first }))
    attach(first, client({ documentHighlightProvider = true }))
    attach(first, client({ documentHighlightProvider = true }))
    for _, buf in ipairs({ first, second }) do
      assert.equals(1, #vim.api.nvim_get_autocmds({
        group = "user_lsp_highlight",
        buf = buf,
        event = "CursorHold",
      }))
    end
  end)

  it("releases only unsupported mappings in the detaching buffer", function()
    local first, second = buffer(nil), buffer(nil)
    vim.keymap.set("n", "gD", "gx", { buf = first, desc = "Filetype mapping" })
    local leaving = client({ inlayHintProvider = true })
    local serving = client()
    attach(first, leaving)
    attach(second, leaving)
    attach(second, serving)
    local function mapping(buf, key)
      return vim.api.nvim_buf_call(buf, function()
        return vim.fn.maparg(key, "n", false, true)
      end)
    end
    vim.keymap.set("n", "gy", "gx", { buf = first, desc = "Project mapping" })
    vim.lsp.get_clients = function(filter)
      return filter.bufnr == first and { leaving } or { leaving, serving }
    end
    for _, buf in ipairs({ second, first }) do
      vim.api.nvim_exec_autocmds("LspDetach", { buf = buf, data = { client_id = leaving.id } })
    end
    assert.is_nil(mapping(first, "gd").buffer)
    assert.equals("Filetype mapping", mapping(first, "gD").desc)
    assert.equals("Project mapping", mapping(first, "gy").desc)
    assert.equals("LSP: Definition", mapping(second, "gd").desc)
    assert.is_nil(mapping(second, "<leader>lh").buffer)
  end)

  it("applies linked-editing toggles to clients supported in their other buffers", function()
    local first = buffer(vim.fn.tempname() .. ".html", "html")
    local second = buffer(vim.fn.tempname() .. ".html", "html")
    local one = client({ linkedEditingRangeProvider = true })
    attach(first, one)
    local two = client()
    two.capabilities.textDocument.linkedEditingRange.dynamicRegistration = true
    two:_register_dynamic({
      {
        id = "other-html",
        method = "textDocument/linkedEditingRange",
        registerOptions = { documentSelector = { { pattern = vim.api.nvim_buf_get_name(second) } } },
      },
    })
    two.attached_buffers[second] = "html"
    vim.api.nvim_set_current_buf(first)
    vim.lsp.get_clients = function()
      return { one, two }
    end
    for _, key in ipairs(vim.api.nvim_buf_get_keymap(first, "n")) do
      if key.desc == "LSP: Toggle linked tag editing" then key.callback() end
    end
    assert.are.same({ { true, one.id }, { false, one.id }, { false, two.id } }, linked)
  end)

  it(
    "switches literal headers once, keeping a modified source and ignoring late replies",
    function()
      local path = vim.fn.tempname() .. "[1].h"
      vim.fn.writefile({ "// header" }, path)
      local buf = buffer(vim.fn.tempname() .. ".cpp", "cpp")
      vim.api.nvim_set_current_buf(buf)
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "draft" })
      local c, other = client(), client()
      c.name = "clangd"
      local calls, reply = 0
      c.request = function(_, method, params, cb)
        assert.equals("textDocument/switchSourceHeader", method)
        assert.equals(vim.uri_from_bufnr(buf), params.uri)
        calls, reply = calls + 1, cb
        return true, 1
      end
      attach(buf, other)
      assert.equals("", vim.fn.maparg("<leader>ch", "n"))
      attach(buf, c)
      vim.lsp.get_clients = function()
        return { c, other }
      end
      local function press()
        vim.api.nvim_feedkeys(" ch", "mx", false)
      end
      press()
      reply(nil, "")
      assert.equals(buf, vim.api.nvim_get_current_buf())
      press()
      vim.api.nvim_set_current_buf(buffer(vim.fn.tempname() .. ".cpp", "cpp"))
      reply(nil, vim.uri_from_fname(path))
      assert.is_false(vim.fn.getline(1) == "// header")
      vim.api.nvim_set_current_buf(buf)
      press()
      assert.equals(3, calls)
      reply(nil, vim.uri_from_fname(path))
      assert.equals("// header", vim.fn.getline(1))
      vim.fn.delete(path)
      table.insert(buffers, vim.api.nvim_get_current_buf())
      assert.is_true(vim.bo[buf].modified)
      vim.api.nvim_set_current_buf(buf)
      vim.api.nvim_exec_autocmds(
        "LspDetach",
        { group = "user_lsp_attach", buf = buf, data = { client_id = c.id } }
      )
      assert.equals("", vim.fn.maparg("<leader>ch", "n"))
    end
  )

  for _, race in ipairs({ "rename", "shutdown", "reattach" }) do
    it("ignores a pending clangd header switch after " .. race, function()
      local buf = buffer(vim.fn.tempname() .. ".cpp", "cpp")
      vim.api.nvim_set_current_buf(buf)
      vim.api.nvim_set_current_line("int draft;")
      local header = vim.fn.tempname() .. ".h"
      vim.fn.writefile({ "// old header" }, header)
      local c, reply = client()
      c.name = "clangd"
      c.request = function(_, _, _, cb)
        reply = cb
        return true, 1
      end
      attach(buf, c)
      vim.lsp.get_clients = function()
        return { c }
      end
      vim.api.nvim_feedkeys(" ch", "mx", false)
      if race == "rename" then
        vim.api.nvim_buf_set_name(buf, vim.fn.tempname() .. ".cpp")
      elseif race == "reattach" then
        vim.api.nvim_exec_autocmds("LspDetach", { buf = buf, data = { client_id = c.id } })
        c.attached_buffers[buf] = nil
        start_attach(buf, c)
      else
        c:stop(true)
      end
      assert.is_truthy(c.attached_buffers[buf])
      reply(nil, vim.uri_from_fname(header))
      vim.fn.delete(header)
      assert.equals(buf, vim.api.nvim_get_current_buf())
      assert.equals("int draft;", vim.api.nvim_get_current_line())
    end)
  end

  it("cancels only superseded clangd actions on their original client", function()
    local buf = buffer(vim.fn.tempname() .. ".cpp", "cpp")
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_set_current_line("int demo;")
    local actions = require("config.clang_actions")
    local one, two = client(), client()
    local owner, cancelled, replies = one, {}, {}
    for _, c in ipairs({ one, two }) do
      c.name = "clangd"
      attach(buf, c)
      -- Exercise Neovim's actual pending/cancel/complete bookkeeping. IDs
      -- overlap between clients, and cancellation can race a successful reply.
      local id = 0
      c.rpc.request = function(_, _, callback, complete)
        id = id + 1
        local current = id
        replies[#replies + 1] = function()
          complete(current)
          callback(nil, { { name = "demo" } }, current)
        end
        return true, current
      end
      c.rpc.notify = function(method, params)
        assert.equals("$/cancelRequest", method)
        table.insert(cancelled, { c.id, params.id })
        return true
      end
    end
    vim.lsp.get_clients = function()
      return { owner }
    end
    actions.request(actions.symbol)
    owner = two
    actions.request(actions.header)
    assert.same({ { one.id, 1 } }, cancelled)
    replies[1]()
    assert.is_nil(vim.b.lsp_floating_preview)
    actions.request(actions.symbol)
    assert.same({ { one.id, 1 }, { two.id, 1 } }, cancelled)
    replies[2]()
    replies[3]()
    assert.is_truthy(vim.b.lsp_floating_preview)
    vim.api.nvim_win_close(vim.b.lsp_floating_preview, true)
    -- Supersede a request inside the pending event, before its caller has
    -- the ID. The completed preview request must be left alone.
    vim.api.nvim_create_autocmd("LspRequest", {
      buffer = buf,
      once = true,
      callback = function()
        actions.request(actions.symbol)
      end,
    })
    actions.request(actions.header)
    assert.same({ { one.id, 1 }, { two.id, 1 }, { two.id, 3 } }, cancelled)
    replies[4]()
    replies[5]()
    vim.api.nvim_win_close(vim.b.lsp_floating_preview, true)
  end)

  it("shows clangd symbol info in a non-focusing preview only for supported filetypes", function()
    local c = client()
    c.name = "clangd"
    local lua = buffer(vim.fn.tempname() .. ".lua", "lua")
    vim.api.nvim_set_current_buf(lua)
    attach(lua, c)
    assert.equals("", vim.fn.maparg("<leader>lS", "n"))
    local buf = buffer(vim.fn.tempname() .. ".c", "c")
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_set_current_line("int demo;")
    vim.api.nvim_win_set_cursor(0, { 1, 4 })
    attach(buf, c)
    vim.lsp.get_clients = function()
      return { c }
    end
    local reply
    c.request = function(_, method, params, cb)
      assert.equals("textDocument/symbolInfo", method)
      assert.equals(4, params.position.character)
      reply = cb
      return true, 1
    end
    local win = vim.api.nvim_get_current_win()
    vim.api.nvim_feedkeys(" lS", "mx", false)
    reply(nil, {})
    assert.is_nil(vim.b.lsp_floating_preview)
    vim.api.nvim_feedkeys(" lS", "mx", false)
    reply(nil, { { name = "demo", containerName = "sample" } })
    local preview = vim.b.lsp_floating_preview
    assert.equals(win, vim.api.nvim_get_current_win())
    assert.same(
      { "Name: demo", "Container: sample" },
      vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(preview), 0, -1, false)
    )
    vim.api.nvim_win_close(preview, true)
    vim.api.nvim_feedkeys(" lS", "mx", false)
    reply(nil, { { name = "demo", containerName = vim.NIL } })
    preview = vim.b.lsp_floating_preview
    assert.same(
      { "Name: demo" },
      vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(preview), 0, -1, false)
    )
    vim.api.nvim_win_close(preview, true)
  end)

  describe("Space la", function()
    local api = vim.api
    local line = "  for (int i = 0; i < n; ++i) // π"
    local buf, servers, requests, menu, notices, select
    local fix = { title = "Use range-based for loop instead", data = { id = 7 } }

    local function server()
      local c = client({ codeActionProvider = { resolveProvider = true } })
      c.offset_encoding = "utf-16"
      c.request = function(_, method, params, callback)
        table.insert(requests, {
          method = method,
          params = params,
          respond = function(result, err)
            callback(
              err,
              result,
              { bufnr = buf, client_id = c.id, method = method, params = params }
            )
          end,
        })
        return true, #requests
      end
      attach(buf, c)
      table.insert(servers, c)
      return c
    end

    before_each(function()
      select = vim.ui.select
      buf = buffer(vim.fn.tempname() .. ".cpp", "cpp")
      api.nvim_set_current_buf(buf)
      api.nvim_buf_set_lines(buf, 0, -1, false, { line })
      vim.cmd("normal! $")
      servers, requests, menu, notices = {}, {}, nil, {}
      local c = server()
      local ns = vim.lsp.diagnostic.get_namespace(c.id)
      vim.diagnostic.set(ns, buf, {
        {
          lnum = 0,
          col = 2,
          end_col = 5,
          message = fix.title,
          user_data = { lsp = { message = fix.title, data = { id = 7 } } },
        },
      })
      vim.lsp.get_clients = function()
        return servers
      end
      vim.ui.select = function(items, opts, choose)
        menu = { items = items, choose = choose, label = opts.format_item(items[1]) }
      end
      vim.notify = function(msg)
        table.insert(notices, msg)
      end
    end)

    after_each(function()
      vim.ui.select = select
      vim.cmd("normal! \27")
    end)

    it("finds the fix beside an end-of-line hint and resolves it only after selection", function()
      api.nvim_feedkeys(" la", "mx", false)
      local cursor = requests[1].params
      assert.same(cursor.range.start, cursor.range["end"])
      assert.equals(0, #cursor.context.diagnostics)
      requests[1].respond({})
      assert.equals(2, #requests)
      local wide = requests[2].params
      assert.equals(0, wide.range.start.character)
      assert.equals(vim.str_utfindex(line, "utf-16"), wide.range["end"].character)
      assert.equals(7, wide.context.diagnostics[1].data.id)
      requests[2].respond({ fix })
      assert.equals(fix.title, menu.label)
      assert.equals(line, api.nvim_get_current_line())
      menu.choose(menu.items[1])
      assert.equals("codeAction/resolve", requests[3].method)
      local edit = { range = wide.range, newText = "  for (auto &x : a)" }
      requests[3].respond({
        title = fix.title,
        edit = { changes = { [vim.uri_from_bufnr(buf)] = { edit } } },
      })
      assert.equals(edit.newText, api.nvim_get_current_line())
      assert.same({}, notices)
    end)

    it("uses end-exclusive multiline diagnostics and keeps point hints", function()
      api.nvim_buf_set_lines(buf, 0, -1, false, { "first line", "middle", "last" })
      local ns = vim.lsp.diagnostic.get_namespace(servers[1].id)
      local function diagnostic(id, row, col, last, stop)
        return {
          lnum = row,
          col = col,
          end_lnum = last,
          end_col = stop,
          message = fix.title,
          user_data = { lsp = { message = fix.title, data = { id = id } } },
        }
      end
      vim.diagnostic.set(ns, buf, {
        diagnostic(1, 0, 5, 2, 2),
        diagnostic(2, 0, 1, 1, 0),
        diagnostic(3, 2, 2, 2, 2),
      })
      local function check(row, col, expected)
        api.nvim_win_set_cursor(0, { row, col })
        api.nvim_feedkeys(" la", "mx", false)
        local got = {}
        for _, item in ipairs(requests[#requests].params.context.diagnostics) do
          table.insert(got, item.data.id)
        end
        table.sort(got)
        assert.same(expected, got)
      end
      check(2, 0, { 1 })
      requests[#requests].respond({})
      assert.equals(2, #requests)
      local wide = requests[2].params.context.diagnostics
      assert.equals(1, #wide)
      assert.equals(1, wide[1].data.id)
      check(3, 1, { 1 })
      check(3, 2, { 3 })
      check(1, 4, { 2 })
      check(1, 5, { 1, 2 })
    end)

    it("does not widen a request when its last server is shutting down", function()
      api.nvim_feedkeys(" la", "mx", false)
      servers[1]:stop(true)
      requests[1].respond({})
      assert.equals(1, #requests)
      assert.is_nil(menu)
    end)

    it("shows a live result when a peer cannot send its request", function()
      local peer = server()
      peer.request = function()
        return false
      end
      api.nvim_feedkeys(" la", "mx", false)
      requests[1].respond({ fix })
      assert.is_not_nil(menu)
      assert.equals(fix.title, menu.items[1].action.title)
      assert.same({}, notices)
    end)

    it("owns at most one detach listener and never widens a failed send", function()
      local function watches()
        return #api.nvim_get_autocmds({ group = "user_lsp_actions", event = "LspDetach" })
      end
      api.nvim_feedkeys(" la la", "mx", false)
      assert.equals(1, watches())
      requests[1].respond({})
      assert.equals(1, watches())
      servers[1].request = function()
        return false
      end
      api.nvim_feedkeys(" la", "mx", false)
      assert.equals(0, watches())
      requests[2].respond({ fix })
      assert.is_nil(menu)
      assert.equals(1, #notices)
      assert.matches("request failed", notices[1])
    end)

    it("finishes after a silent detach even when a client replied inline", function()
      local peer = server()
      local send = servers[1].request
      servers[1].request = function(...)
        local ok, id = send(...)
        requests[id].respond({ fix })
        return ok, id
      end
      api.nvim_feedkeys(" la", "mx", false)
      assert.is_nil(menu)
      api.nvim_exec_autocmds("LspDetach", { buf = buf, data = { client_id = peer.id } })
      peer.attached_buffers[buf] = nil
      drain()
      assert.is_not_nil(menu)
      local shown = menu
      requests[2].respond({ { title = "Too late" } })
      assert.equals(shown, menu)
      assert.equals(1, #menu.items)
    end)

    local function reattach(c)
      api.nvim_exec_autocmds("LspDetach", { buf = buf, data = { client_id = c.id } })
      c.attached_buffers[buf] = nil
      start_attach(buf, c)
      drain()
    end

    it("does not wait for a detached peer that immediately reattaches", function()
      local peer = server()
      api.nvim_feedkeys(" la", "mx", false)
      requests[1].respond({ fix })
      reattach(peer)
      assert.is_not_nil(menu)
      requests[2].respond({ { title = "Old attachment" } })
      assert.equals(1, #menu.items)
      assert.equals(fix.title, menu.items[1].action.title)
    end)

    it("discards disabled cursor actions from a detached owner during line fallback", function()
      local peer = server()
      api.nvim_feedkeys(" la", "mx", false)
      requests[1].respond({})
      requests[2].respond({ { title = "Unavailable", disabled = { reason = "Read only" } } })
      reattach(peer)
      requests[3].respond({})
      assert.is_nil(menu)
      assert.same({ "No code actions available" }, notices)
    end)

    it("rejects an old resolve after the same server reattaches", function()
      api.nvim_feedkeys(" la", "mx", false)
      requests[1].respond({ fix })
      menu.choose(menu.items[1])
      reattach(servers[1])
      local edit = { range = requests[1].params.range, newText = "stale" }
      requests[2].respond({ edit = { changes = { [vim.uri.from_buf(buf)] = { edit } } } })
      assert.equals(line, api.nvim_get_current_line())
    end)

    it("releases the detach listener when an edit invalidates the resolve", function()
      api.nvim_feedkeys(" la", "mx", false)
      requests[1].respond({ fix })
      menu.choose(menu.items[1])
      api.nvim_set_current_line("changed")
      requests[2].respond(nil, { message = "stale" })
      assert.same({}, notices)
      assert.equals(0, #api.nvim_get_autocmds({ group = "user_lsp_actions", event = "LspDetach" }))
    end)

    it("consumes a cancelled selection even if a delayed callback follows", function()
      api.nvim_feedkeys(" la", "mx", false)
      requests[1].respond({ fix })
      menu.choose(nil)
      menu.choose(menu.items[1])
      assert.equals(1, #requests)
    end)

    it("reports an unsent resolve and keeps a usable original edit", function()
      api.nvim_feedkeys(" la", "mx", false)
      local edit = { range = requests[1].params.range, newText = "fixed" }
      local actions = {
        fix,
        { title = "Local edit", edit = { changes = { [vim.uri_from_bufnr(buf)] = { edit } } } },
      }
      requests[1].respond(actions)
      local send = servers[1].request
      servers[1].request = function(self, method, ...)
        if method == "codeAction/resolve" then return false end
        return send(self, method, ...)
      end
      menu.choose(menu.items[1])
      assert.matches("resolve", notices[1])
      api.nvim_feedkeys(" la", "mx", false)
      requests[2].respond(actions)
      menu.choose(menu.items[2])
      assert.matches("fixed", api.nvim_get_current_line())
      assert.equals(1, #notices)
    end)

    it("keeps live actions but drops stopped owners before and after selection", function()
      local second = server()
      api.nvim_feedkeys(" la", "mx", false)
      servers[1]:stop(true)
      requests[1].respond({ { title = "Stale" } })
      requests[2].respond({ fix })
      assert.equals(1, #menu.items)
      assert.equals(fix.title, menu.items[1].action.title)
      second:stop(true)
      menu.choose(menu.items[1])
      assert.equals(2, #requests)
    end)

    it("discards a resolved edit when its owner stops before detach", function()
      api.nvim_feedkeys(" la", "mx", false)
      requests[1].respond({ fix })
      menu.choose(menu.items[1])
      servers[1]:stop(true)
      local edit = { range = requests[1].params.range, newText = "stale" }
      requests[2].respond({
        title = fix.title,
        edit = { changes = { [vim.uri_from_bufnr(buf)] = { edit } } },
      })
      assert.equals(line, api.nvim_get_current_line())
    end)

    it("does not offer actions for the old URI after a rename", function()
      api.nvim_feedkeys(" la", "mx", false)
      api.nvim_buf_set_name(buf, vim.fn.tempname() .. ".cpp")
      requests[1].respond({ fix })
      assert.is_nil(menu)
    end)

    it("waits for the other server and never widens after menu cancellation", function()
      server()
      api.nvim_win_set_cursor(0, { 1, 2 })
      api.nvim_feedkeys(" la", "mx", false)
      assert.equals(1, #requests[1].params.context.diagnostics)
      assert.equals(0, #requests[2].params.context.diagnostics)
      requests[1].respond({})
      assert.is_nil(menu)
      requests[2].respond({ fix })
      menu.choose(nil)
      assert.equals(2, #requests)
      assert.same({}, notices)
    end)

    it("widens a disabled-only result and runs a selected Command on its owning client", function()
      local ran
      servers[1].commands.example = function(_, ctx)
        ran = ctx.bufnr
      end
      api.nvim_feedkeys(" la", "mx", false)
      requests[1].respond({ { title = "Unavailable", disabled = { reason = "Read only" } } })
      requests[2].respond({ { title = "Run", command = "example" } })
      assert.is_nil(ran)
      menu.choose(menu.items[1])
      assert.equals(buf, ran)
      assert.equals(2, #requests)
    end)

    it("does not treat server errors or superseded replies as empty results", function()
      api.nvim_feedkeys(" la la", "mx", false)
      requests[1].respond({})
      requests[2].respond(nil, { code = -32603, message = "Request failed" })
      assert.equals(2, #requests)
      assert.same({ "Request failed" }, notices)
    end)

    it("reports an empty result once after both requests", function()
      api.nvim_feedkeys(" la", "mx", false)
      requests[1].respond(nil)
      requests[2].respond({})
      assert.equals(2, #requests)
      assert.same({ "No code actions available" }, notices)
    end)

    it("preserves an explicit Visual range even when empty of actions", function()
      api.nvim_feedkeys("0vl la", "mx", false)
      assert.equals(2, requests[1].params.range["end"].character)
      requests[1].respond({})
      assert.equals(1, #requests)
      assert.same({ "No code actions available" }, notices)
    end)

    it("ignores a late empty response after moving and a late fix after editing", function()
      api.nvim_feedkeys(" la", "mx", false)
      api.nvim_win_set_cursor(0, { 1, 0 })
      requests[1].respond({})
      assert.equals(1, #requests)
      api.nvim_feedkeys(" la", "mx", false)
      requests[2].respond({})
      api.nvim_set_current_line("newer draft")
      requests[3].respond({ fix })
      assert.is_nil(menu)
      assert.same({}, notices)
    end)
  end)
end)

describe("real LSP detach events", function()
  local api = vim.api
  local ids, root, buf

  after_each(function()
    for _, id in ipairs(ids) do
      local client = vim.lsp.get_client_by_id(id)
      if client then client:stop(true) end
    end
    if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    vim.fn.delete(root, "rf")
  end)

  it("drops references before shared mappings when the only highlighter leaves", function()
    require("lazy").load({ plugins = { "nvim-lspconfig" } })
    ids, root = {}, vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    buf = api.nvim_create_buf(true, false)
    api.nvim_buf_set_name(buf, root .. "/source.txt")
    api.nvim_buf_set_lines(buf, 0, -1, false, { "name" })
    vim.keymap.set("n", "gd", "gx", { buf = buf, desc = "Original" })
    for _, name in ipairs({ "highlighter", "other" }) do
      ids[#ids + 1] = assert(vim.lsp.start({
        name = name,
        root_dir = root,
        cmd = {
          vim.v.progpath,
          "-u",
          "NONE",
          "-i",
          "NONE",
          "-l",
          vim.fn.getcwd() .. "/tests/fixtures/lsp_initialize.lua",
          root .. "/" .. name,
        },
        on_init = function(client)
          client.server_capabilities.documentHighlightProvider = client.name == "highlighter"
        end,
      }, { bufnr = buf }))
    end
    assert.is_true(vim.wait(5000, function()
      return #vim.lsp.get_clients({ bufnr = buf }) == 2
    end))
    local function definition()
      return api.nvim_buf_call(buf, function()
        return vim.fn.maparg("gd", "n", false, true).desc
      end)
    end
    local function holds()
      return #api.nvim_get_autocmds({
        group = "user_lsp_highlight",
        event = "CursorHold",
        buf = buf,
      })
    end
    assert.equals(1, holds())
    assert.equals(0, #api.nvim_get_autocmds({ group = "user_lsp_highlight", event = "LspDetach" }))
    assert.equals("LSP: Definition", definition())
    vim.lsp.buf_detach_client(buf, ids[1])
    assert.equals(0, holds())
    assert.equals("LSP: Definition", definition())
    vim.lsp.buf_detach_client(buf, ids[2])
    assert.equals("Original", definition())
  end)
end)
