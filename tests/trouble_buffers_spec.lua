local api = vim.api
local ns = api.nvim_create_namespace("config.tests.trouble")

local function diagnostic(buf, message)
  vim.diagnostic.set(ns, buf, { { lnum = 0, col = 0, message = message } })
end

local function close()
  vim.cmd.normal("q")
  assert(
    vim.wait(2000, function()
      return not require("trouble").is_open("diagnostics")
    end),
    "expected q to close this tab's diagnostics"
  )
end

-- Drive Lazy's actual mappings. Opening the plugin directly would bypass
-- command parsing, the buffer filter and the host's focus and close options.
local function results(mapping, count, message)
  if mapping then vim.cmd.normal(vim.g.mapleader .. mapping) end
  local items
  assert(
    vim.wait(2000, function()
      if vim.bo.filetype ~= "trouble" then return false end
      items = require("trouble").get_items("diagnostics")
      return #items == count and (not message or items[1].message == message)
    end),
    "expected the focused diagnostics list to update"
  )
  return items
end

describe("Trouble mappings in the installed config", function()
  it("keeps buffer diagnostics separate from another tab's workspace list", function()
    assert.is_nil(package.loaded.trouble)
    local first = api.nvim_get_current_buf()
    local other = api.nvim_create_buf(true, false)
    diagnostic(first, "first")
    diagnostic(other, "second")
    assert.equals(first, results("xX", 1, "first")[1].buf)
    local plugin = require("lazy.core.config").plugins["trouble.nvim"]
    assert.equals("abhi-k9/trouble.nvim", plugin[1])
    local loaded = debug.getinfo(require("trouble").setup, "S").source:sub(2)
    assert.equals(
      assert(vim.uv.fs_realpath(plugin.dir .. "/lua/trouble/init.lua")),
      vim.uv.fs_realpath(loaded)
    )
    local panel = api.nvim_get_current_win()

    -- Republish both while focus is in Trouble, then name the draft.
    diagnostic(other, "unrelated")
    diagnostic(first, "refreshed")
    assert.equals(first, results(nil, 1, "refreshed")[1].buf)
    api.nvim_buf_set_name(first, vim.fn.tempname() .. " renamed.txt")
    vim.cmd.normal("r")
    local renamed = vim.fs.normalize(api.nvim_buf_get_name(first))
    assert(
      vim.wait(2000, function()
        local items = require("trouble").get_items("diagnostics")
        return #items == 1 and items[1].buf == first and items[1].filename == renamed
      end),
      "refresh should pick up the new name without changing buffers"
    )

    vim.cmd("tabnew")
    local second = api.nvim_get_current_buf()
    diagnostic(second, "another tab")
    assert.equals(second, results("xX", 1, "another tab")[1].buf)
    close()
    local all = results("xx", 3)
    local messages = {}
    for _, item in ipairs(all) do
      messages[item.buf] = item.message
    end
    assert.same(
      { [first] = "refreshed", [other] = "unrelated", [second] = "another tab" },
      messages
    )
    close()
    vim.cmd("tabclose!")
    assert.equals(panel, api.nvim_get_current_win())
    assert.equals(first, results(nil, 1, "refreshed")[1].buf)
    close()

    assert.equals(first, results("xX", 1, "refreshed")[1].buf)
    vim.diagnostic.reset(ns, first)
    assert(
      vim.wait(2000, function()
        return api.nvim_get_current_buf() == first and not require("trouble").is_open()
      end),
      "clearing the last local diagnostic should close the focused panel"
    )
    for _, buf in ipairs({ other, second }) do
      if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    end
  end)

  it("opens the editor's location list without replacing quickfix", function()
    local buf = api.nvim_get_current_buf()
    vim.fn.setqflist({ { bufnr = buf, lnum = 1, text = "global" } })
    vim.fn.setloclist(0, { { bufnr = buf, lnum = 1, text = "local" } })
    vim.cmd.normal(vim.g.mapleader .. "xL")
    assert(vim.wait(2000, function()
      return vim.bo.filetype == "trouble"
    end))
    local items = require("trouble").get_items("loclist")
    assert.equals(1, #items)
    assert.equals("local", items[1].text)
    assert.equals("global", vim.fn.getqflist()[1].text)
    require("trouble").close("loclist")
    vim.fn.setqflist({}, "f")
    vim.fn.setloclist(0, {}, "f")
  end)

  it("keeps a single gr result open and jumps to the unsaved UTF-16 target", function()
    local deprecate, aliases = vim.deprecate, {}
    vim.deprecate = function(name, ...)
      if name:match("^vim%.uri_") then aliases[name] = true end
      return deprecate(name, ...)
    end
    local ok, err = pcall(dofile, "tests/fixtures/trouble_references.lua")
    vim.deprecate = deprecate
    assert(ok, err)
    assert.same({}, aliases)
  end)
end)
