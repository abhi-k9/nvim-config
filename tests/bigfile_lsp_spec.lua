describe("large-file LSP policy", function()
  it("avoids didOpen on start and reuse, then resumes after a small reread", function()
    local limit = vim.g.big_file_size
    vim.g.big_file_size = 100
    local root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    local big, small = root .. "/large.txt", root .. "/small.txt"
    vim.fn.writefile({ string.rep("x", 500) }, big)
    vim.fn.writefile({ "small" }, small)
    local starts, documents = 0, {}
    local server = "bigfile_fixture"
    local config = {
      filetypes = { "text" },
      root_dir = root,
      cmd = function(dispatch)
        starts = starts + 1
        local seq, stopped = 0, false
        return {
          request = function(method, _, reply)
            seq = seq + 1
            vim.schedule(function()
              reply(
                nil,
                method == "initialize" and { capabilities = { textDocumentSync = 1 } } or nil
              )
            end)
            return true, seq
          end,
          notify = function(method, params)
            if method == "textDocument/didOpen" then
              documents[params.textDocument.uri] = params.textDocument.text
            elseif method == "textDocument/didChange" then
              documents[params.textDocument.uri] = params.contentChanges[1].text
            end
            return true
          end,
          is_closing = function()
            return stopped
          end,
          terminate = function()
            stopped = true
            dispatch.on_exit(0, 0)
          end,
        }
      end,
    }
    vim.lsp.config(server, config)
    vim.lsp.enable(server)
    local ok, err = xpcall(function()
      vim.cmd.edit({ args = { big } })
      local large_buf = vim.api.nvim_get_current_buf()
      assert.is_true(vim.b.big_file)
      assert.is_false(require("blink.indent").is_enabled({ bufnr = large_buf }))
      assert.is_nil(vim.lsp.start(config))
      assert.equals(0, starts)
      vim.cmd.edit({ args = { small } })
      assert.is_true(vim.wait(2000, function()
        return documents[vim.uri_from_fname(small)] ~= nil
      end))
      local client = vim.lsp.get_clients({ name = server, bufnr = 0 })[1]
      assert.equals(root, client.config.root_dir)
      assert.is_false(vim.lsp.buf_attach_client(large_buf, client.id))
      assert.is_nil(vim.lsp.start(config, { bufnr = large_buf }))
      assert.is_nil(documents[vim.uri_from_fname(big)])
      vim.fn.writefile({ "shrunk" }, big)
      vim.cmd.buffer(large_buf)
      vim.cmd("edit!")
      assert.is_nil(vim.b.big_file)
      assert.is_true(require("blink.indent").is_enabled({ bufnr = large_buf }))
      assert.is_true(vim.wait(2000, function()
        return documents[vim.uri_from_fname(big)] == "shrunk\n"
      end))
      vim.fn.writefile({ string.rep("y", 500) }, big)
      vim.cmd("edit!")
      assert.is_false(vim.lsp.buf_is_attached(large_buf, client.id))
      assert.equals("shrunk\n", documents[vim.uri_from_fname(big)])
      assert.equals(1, starts)
    end, debug.traceback)
    vim.lsp.enable(server, false)
    vim.g.big_file_size = limit
    vim.fn.delete(root, "rf")
    assert.is_true(ok, err)
  end)
end)
