describe("asynchronous LSP formatting", function()
  local original_clients, original_client, original_notify, old_buf, buf, response
  local client, cancelled, messages, request_count, other_buffers, enabled_configs

  before_each(function()
    require("lazy.core.loader").load("mason-lspconfig.nvim", { cmd = "spec" })
    enabled_configs = vim.tbl_keys(vim.lsp._enabled_configs)
    vim.lsp.enable(enabled_configs, false)
    old_buf = vim.api.nvim_get_current_buf()
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, vim.fn.tempname() .. ".lua")
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'local value = "😀";local x=1' })
    response = nil
    cancelled, messages, other_buffers, request_count = {}, {}, {}, 0
    client = {
      id = 9201,
      name = "delayed-formatter",
      offset_encoding = "utf-16",
      handlers = {},
      attached_buffers = { [buf] = vim.bo[buf].filetype },
      is_stopped = function()
        return false
      end,
      server_capabilities = { documentFormattingProvider = true },
      supports_method = function(_, method)
        return method == "textDocument/formatting"
      end,
      request = function(_, method, params, callback, target)
        assert.are.equal("textDocument/formatting", method)
        assert.are.equal(vim.uri.from_buf(buf), params.textDocument.uri)
        assert.are.equal(buf, target)
        response = function(err, edits)
          callback(
            err,
            edits
              or (
                not err
                  and {
                    -- The character after the emoji is UTF-16 offset 18, byte 20.
                    {
                      range = {
                        start = { line = 0, character = 18 },
                        ["end"] = { line = 0, character = 28 },
                      },
                      newText = "; local x = 1",
                    },
                  }
                or nil
              ),
            { client_id = 9201, bufnr = target, method = method }
          )
        end
        request_count = request_count + 1
        return true, request_count
      end,
      cancel_request = function(_, id)
        cancelled[#cancelled + 1] = id
        return true
      end,
    }
    original_clients, original_client, original_notify =
      vim.lsp.get_clients, vim.lsp.get_client_by_id, vim.notify
    vim.lsp.get_clients = function(filter)
      if filter and filter.name and filter.name ~= client.name then return {} end
      if not filter or not filter.method or filter.method == "textDocument/formatting" then
        return { client }
      end
      return {}
    end
    vim.lsp.get_client_by_id = function(id)
      return id == client.id and client or original_client(id)
    end
    vim.notify = function(message)
      messages[#messages + 1] = message
    end
    dofile(vim.fn.getcwd() .. "/lua/plugins/lsp.lua")[1].config()
    vim.api.nvim_exec_autocmds("LspAttach", {
      group = "user_lsp_attach",
      buf = buf,
      data = { client_id = client.id },
    })
    for _, key in ipairs(vim.api.nvim_buf_get_keymap(buf, "n")) do
      if key.desc == "LSP: Format" then key.callback() end
    end
    assert.is_function(response)
  end)

  after_each(function()
    vim.lsp.get_clients, vim.lsp.get_client_by_id, vim.notify =
      original_clients, original_client, original_notify
    if vim.api.nvim_buf_is_valid(old_buf) then vim.api.nvim_set_current_buf(old_buf) end
    if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_delete(buf, { force = true }) end
    for _, other in ipairs(other_buffers) do
      if vim.api.nvim_buf_is_valid(other) then vim.api.nvim_buf_delete(other, { force = true }) end
    end
    vim.lsp.enable(enabled_configs, true)
  end)

  it("applies a delayed formatter response using its negotiated UTF-16 offsets", function()
    response()
    assert.are.same(
      { 'local value = "😀"; local x = 1' },
      vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    )
  end)

  it("discards a response during shutdown before LspDetach", function()
    local before = vim.api.nvim_get_current_line()
    client.is_stopped = function()
      return true
    end
    response()
    assert.equals(before, vim.api.nvim_get_current_line())
  end)

  it("preserves edits made while the formatter response is outstanding", function()
    local changed = { 'local value = "😀";local important=2' }
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, changed)
    response()
    assert.are.same(changed, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  end)

  it("keeps memory and disk in sync if a later save supersedes an explicit format", function()
    response(nil, {})
    local path = vim.api.nvim_buf_get_name(buf)
    vim.cmd.write()
    require("config.lsp_format").format(buf)
    assert.equals(2, request_count)
    vim.cmd.write()
    response()
    local saved = { 'local value = "😀";local x=1' }
    assert.same(saved, vim.fn.readfile(path))
    assert.same(saved, vim.api.nvim_buf_get_lines(buf, 0, -1, true))
    assert.is_false(vim.bo[buf].modified)
  end)

  it("cancels direct formatting before the save formatter can process events", function()
    local settings = require("config.settings")
    settings.configure({ editing = { format_on_save = true } })
    local conform = require("conform")
    local format, during = conform.format
    local original = vim.api.nvim_get_current_line()
    conform.format = function()
      response()
      during = vim.api.nvim_get_current_line()
    end
    local ok, err = pcall(vim.cmd.write)
    conform.format = format
    settings.reset()
    assert(ok, err)
    assert.equals(original, during)
    assert.same({ original }, vim.fn.readfile(vim.api.nvim_buf_get_name(buf)))
    assert.same({ 1 }, cancelled)
  end)

  it("supersedes direct formatting before a manual Conform request", function()
    local conform = require("conform")
    local format = conform.format
    local original = vim.api.nvim_get_current_line()
    conform.format = function()
      response()
    end
    local ok, err = pcall(dofile("lua/plugins/formatting.lua")[1].keys[1][2])
    conform.format = format
    assert(ok, err)
    assert.equals(original, vim.api.nvim_get_current_line())
    assert.same({ 1 }, cancelled)
  end)

  it("drops a reply after dynamic formatting support is withdrawn", function()
    local original = vim.api.nvim_get_current_line()
    client.supports_method = function()
      return false
    end
    response()
    assert.equals(original, vim.api.nvim_get_current_line())
  end)

  it("saves the chosen Conform formatter's output before a stale LSP reply arrives", function()
    local conform = require("conform")
    local ran = 0
    vim.bo[buf].filetype = "format_probe"
    conform.setup({
      format_on_save = { timeout_ms = 500 },
      formatters_by_ft = { format_probe = { "audit_formatter" } },
      formatters = {
        audit_formatter = {
          format = function(_, _, lines, done)
            ran = ran + 1
            done(nil, { lines[1]:upper() })
          end,
        },
      },
    })
    local path = vim.api.nvim_buf_get_name(buf)
    vim.cmd.write()
    vim.api.nvim_buf_set_lines(buf, 0, -1, true, { "later edit" })
    vim.cmd.write()
    response()
    assert.equals(2, ran)
    assert.equals(1, request_count)
    assert.same({ "LATER EDIT" }, vim.fn.readfile(path))
    assert.same({ "LATER EDIT" }, vim.api.nvim_buf_get_lines(buf, 0, -1, true))
    conform.formatters_by_ft.format_probe, conform.formatters.audit_formatter = nil, nil
    conform.setup({})
  end)

  it("falls back to LSP on save when Prettier launchers have no Node runtime", function()
    response(nil, {})
    local executable = vim.fn.executable
    local conform = require("conform")
    vim.bo[buf].filetype = "json"
    local calls = 0
    client.request_sync = function(_, method, _, _, target)
      assert.equals("textDocument/formatting", method)
      assert.equals(buf, target)
      calls = calls + 1
      return {
        result = {
          {
            range = { start = { line = 0, character = 0 }, ["end"] = { line = 1, character = 0 } },
            newText = "formatted by LSP\n",
          },
        },
      }
    end
    vim.fn.executable = function(cmd)
      if cmd == "node" then return 0 end
      if cmd == "prettier" or cmd == "prettierd" then return 1 end
      return executable(cmd)
    end
    conform.setup({ format_on_save = { timeout_ms = 500 } })
    local ok, err = pcall(function()
      vim.cmd.write()
      assert.equals(1, calls)
      assert.same({ "formatted by LSP" }, vim.api.nvim_buf_get_lines(buf, 0, -1, true))
      assert.same({ "formatted by LSP" }, vim.fn.readfile(vim.api.nvim_buf_get_name(buf)))
    end)
    vim.fn.executable = executable
    conform.setup({})
    assert(ok, err)
  end)

  it("ignores a late Conform LSP fallback after the buffer is wiped", function()
    response(nil, {})
    vim.bo[buf].filetype = "format_probe"
    client.request_sync = require("vim.lsp.client").request_sync
    local conform_spec = dofile(vim.fn.getcwd() .. "/lua/plugins/formatting.lua")[1]
    local conform = require("conform")
    local previous = conform.default_format_opts.timeout_ms
    conform.default_format_opts.timeout_ms = 25
    local ok, err = pcall(conform_spec.keys[1][2])
    conform.default_format_opts.timeout_ms = previous
    assert(ok, err)
    assert.same({ 2 }, cancelled)
    assert.equals(2, request_count)
    vim.api.nvim_buf_delete(buf, { force = true })
    assert.has_no.errors(response)
  end)

  it("ignores a late response after its buffer was deleted", function()
    vim.api.nvim_buf_delete(buf, { force = true })
    assert.are.same({ 1 }, cancelled)
    assert.has_no.errors(response)
    assert.is_false(vim.api.nvim_buf_is_valid(buf))
  end)

  it("resolves buffer zero before cancelling a superseded request", function()
    local stale = response
    require("config.lsp_format").format(0)
    assert.are.same({ 1 }, cancelled)
    stale()
    assert.are.equal(
      'local value = "😀";local x=1',
      vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    )
    response()
    assert.are.equal(
      'local value = "😀"; local x = 1',
      vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    )
  end)

  it("cancels a request if the buffer is renamed before its response", function()
    vim.api.nvim_buf_set_name(buf, vim.fn.tempname() .. ".lua")
    assert.are.same({ 1 }, cancelled)
    response()
    assert.are.equal(
      'local value = "😀";local x=1',
      vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    )
  end)

  it("discards a detached server response even when LspDetach was suppressed", function()
    local original = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    client.attached_buffers[buf] = nil
    response()
    assert.are.same(original, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  end)

  it("cancels a request when its server detaches", function()
    vim.api.nvim_exec_autocmds("LspDetach", { buf = buf, data = { client_id = client.id } })
    assert.are.same({ 1 }, cancelled)
    response()
    assert.are.equal(
      'local value = "😀";local x=1',
      vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    )
  end)

  it("bounds a stalled request and ignores a response arriving after timeout", function()
    require("config.lsp_format").format(buf, { timeout_ms = 15 })
    assert.is_true(vim.wait(1000, function()
      return #cancelled == 2
    end, 5))
    assert.are.same({ 1, 2 }, cancelled)
    assert.are.equal("[LSP] Formatting timed out", messages[#messages])
    response()
    assert.are.equal(
      'local value = "😀";local x=1',
      vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    )
  end)

  it("reports server errors without applying text or leaving the request active", function()
    response({ code = -32603, message = "format failed" })
    assert.are.equal("[LSP] delayed-formatter: format failed", messages[#messages])
    response()
    assert.are.equal(
      'local value = "😀";local x=1',
      vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    )
  end)

  it("does not run a CLI formatter when no LSP formatter is attached", function()
    vim.lsp.get_clients = function()
      return {}
    end
    require("config.lsp_format").format(buf)
    assert.are.same({ 1 }, cancelled)
    assert.are.equal(
      "[LSP] No formatting server attached. Use :checkhealth vim.lsp or :ConformInfo.",
      messages[#messages]
    )
    assert.are.equal(
      'local value = "😀";local x=1',
      vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    )
  end)

  it("reports a request refused by a stopped server", function()
    client.request = function()
      return false
    end
    require("config.lsp_format").format(buf)
    assert.are.equal("[LSP] delayed-formatter: format request failed", messages[#messages])
    assert.are.same({}, vim.api.nvim_get_autocmds({ event = "BufFilePost", buf = buf }))
  end)

  local function native_request_client()
    local Client = require("vim.lsp.client")
    client.flags, client.requests, client._log_prefix = {}, {}, "format-spec"
    client.request, client._process_request = Client.request, Client._process_request
    client.rpc = {
      request = function(_, _, callback)
        request_count = request_count + 1
        response = callback
        return true, request_count
      end,
    }
  end

  for _, nested in ipairs({ false, true }) do
    it(
      "cancels a request after an LspRequest rename (nested hooks: " .. tostring(nested) .. ")",
      function()
        native_request_client()
        local before = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
        vim.api.nvim_create_autocmd("LspRequest", {
          buf = buf,
          once = true,
          nested = nested,
          callback = function()
            vim.api.nvim_buf_set_name(buf, vim.fn.tempname() .. ".lua")
          end,
        })
        require("config.lsp_format").format(buf)
        assert.are.same({ 1, 2 }, cancelled)
        assert.are.same({}, vim.api.nvim_get_autocmds({ event = "BufFilePost", buf = buf }))
        response(nil, {
          {
            range = { start = { line = 0, character = 0 }, ["end"] = { line = 0, character = 1 } },
            newText = "stale",
          },
        })
        assert.are.same(before, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
      end
    )
  end

  it(
    "cancels only the superseded request when a native LspRequest hook starts a new format",
    function()
      native_request_client()
      vim.api.nvim_create_autocmd("LspRequest", {
        buf = buf,
        once = true,
        callback = function()
          require("config.lsp_format").format(buf)
        end,
      })
      require("config.lsp_format").format(buf)
      assert.are.same({ 1, 2 }, cancelled)
      assert.equals(3, request_count)
      require("config.lsp_format").format(buf)
      assert.are.same({ 1, 2, 3 }, cancelled)
      response(nil, {})
    end
  )

  it("keeps later servers on the original buffer after focus changes", function()
    local reply
    local second = vim.tbl_extend("force", client, {
      id = 9202,
      request = function(_, _, params, callback, target)
        assert.are.equal(buf, target)
        assert.are.equal(vim.uri.from_buf(buf), params.textDocument.uri)
        assert.are.equal(6, params.options.tabSize)
        assert.is_true(params.options.insertSpaces)
        reply = callback
        return true, 99
      end,
    })
    vim.bo[buf].shiftwidth, vim.bo[buf].expandtab = 6, true
    vim.lsp.get_clients = function()
      return { client, second }
    end
    require("config.lsp_format").format(buf)
    local other = vim.api.nvim_create_buf(true, false)
    other_buffers[#other_buffers + 1] = other
    vim.bo[other].shiftwidth, vim.bo[other].expandtab = 3, false
    vim.api.nvim_set_current_buf(other)
    response()
    assert.is_function(reply)
    reply(nil, {})
    assert.are.equal(
      'local value = "😀"; local x = 1',
      vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    )
    assert.are.same({ "" }, vim.api.nvim_buf_get_lines(other, 0, -1, false))
  end)

  it("tracks the outstanding request after a synchronous in-process response", function()
    local immediate = vim.tbl_extend("force", client, {
      id = 9203,
      request = function(_, _, _, callback)
        callback(nil, vim.NIL)
        return true, 88
      end,
    })
    vim.lsp.get_clients = function()
      return { immediate, client }
    end
    require("config.lsp_format").format(buf)
    require("config.lsp_format").format(buf)
    assert.are.same({ 1, 2 }, cancelled)
    response(nil, {})
    assert.are.equal(
      'local value = "😀";local x=1',
      vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    )
  end)
end)
