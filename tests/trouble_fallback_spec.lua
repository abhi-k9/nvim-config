-- Each spec has a private Neovim process. Remove Lazy's command stub here
-- so both consumers encounter the same missing command as a disabled spec.
describe("editing without the Trouble command", function()
  local dir
  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile({ "-- TODO: fixture", "return true" }, dir .. "/sample.lua")
    vim.cmd.lcd({ args = { dir } })
    vim.cmd.edit("sample.lua")
    if vim.fn.exists(":Trouble") == 2 then vim.api.nvim_del_user_command("Trouble") end
  end)

  after_each(function()
    vim.cmd("silent! cclose")
    vim.cmd.lcd({ args = { vim.fn.getcwd(-1, -1) } })
    vim.fn.delete(dir, "rf")
  end)

  it("uses the editor's references action on an attached buffer", function()
    local get, references = vim.lsp.get_client_by_id, vim.lsp.buf.references
    local calls = 0
    vim.lsp.buf.references = function()
      calls = calls + 1
    end
    vim.lsp.get_client_by_id = function(id)
      if id ~= 876 then return get(id) end
      return {
        id = id,
        name = "fixture",
        supports_method = function()
          return false
        end,
      }
    end
    local ok, err = pcall(function()
      vim.api.nvim_exec_autocmds(
        "LspAttach",
        { group = "user_lsp_attach", data = { client_id = 876 } }
      )
      vim.cmd.normal("gr")
    end)
    vim.lsp.get_client_by_id, vim.lsp.buf.references = get, references
    assert.is_true(ok, tostring(err))
    assert.equals(1, calls)
    assert.is_nil(package.loaded.trouble)
  end)

  it("opens the actual TODO search results in quickfix", function()
    -- The harness runs before VimEnter. Let todo-comments finish its
    -- zero-delay startup work before simulating interactive input.
    local ready = false
    vim.defer_fn(function()
      ready = true
    end, 0)
    assert.is_true(vim.wait(1000, function()
      return ready
    end))
    vim.cmd.normal(vim.g.mapleader .. "xt")
    assert.is_true(vim.wait(3000, function()
      return vim.bo.buftype == "quickfix" and #vim.fn.getqflist() == 1
    end))
    local item = vim.fn.getqflist()[1]
    assert.equals(1, item.lnum)
    assert.matches("fixture", item.text)
    assert.is_nil(package.loaded.trouble)
  end)
end)
