describe("formatting requested from a cancellation hook", function()
  for _, immediate in ipairs({ false, true }) do
    it(
      "keeps the newest request when cancellation reenters (immediate="
        .. tostring(immediate)
        .. ")",
      function()
        local format = require("config.lsp_format").format
        local buf = vim.api.nvim_create_buf(true, false)
        local get_clients = vim.lsp.get_clients
        local replies, cancellations = {}, {}
        local function insertion(text)
          return {
            {
              range = { start = { line = 0, character = 0 }, ["end"] = { line = 0, character = 0 } },
              newText = text,
            },
          }
        end
        local client = {
          id = 7007,
          name = "cancel-hook",
          offset_encoding = "utf-8",
          attached_buffers = { [buf] = vim.bo[buf].filetype },
          is_stopped = function()
            return false
          end,
          supports_method = function()
            return true
          end,
          request = function(_, _, _, reply)
            replies[#replies + 1] = reply
            if #replies == 2 and immediate then reply(nil, insertion("newest")) end
            return true, #replies
          end,
          cancel_request = function(_, id)
            cancellations[#cancellations + 1] = id
            if id == 1 then format(buf) end
          end,
        }
        vim.lsp.get_clients = function()
          return { client }
        end
        local ok, err = pcall(function()
          format(buf)
          format(buf)
          assert.equals(2, #replies)
          replies[1](nil, insertion("stale"))
          if not immediate then
            assert.same({ "" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
            replies[2](nil, insertion("newest"))
          end
          assert.same({ "newest" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
          assert.same({ 1 }, cancellations)
          assert.same({}, vim.api.nvim_get_autocmds({ event = "BufFilePost", buf = buf }))
        end)
        vim.lsp.get_clients = get_clients
        vim.api.nvim_buf_delete(buf, { force = true })
        assert(ok, err)
      end
    )
  end
end)
