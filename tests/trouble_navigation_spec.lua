local api = vim.api

local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), "xt", false)
end

describe("quickfix navigation before and after Trouble opens", function()
  local buf, path

  before_each(function()
    path = vim.fn.tempname() .. ".txt"
    vim.fn.writefile({ "first", "second", "third", "fourth" }, path)
    vim.cmd.edit({ args = { path } })
    buf = api.nvim_get_current_buf()
    local entries = {}
    for i = 1, 4 do
      entries[i] = { bufnr = buf, lnum = i, text = "Item " .. i }
    end
    vim.fn.setqflist(entries)
  end)

  after_each(function()
    if package.loaded.trouble then require("trouble").close() end
    vim.fn.setqflist({}, "f")
    api.nvim_buf_delete(buf, { force = true })
    vim.fn.delete(path)
  end)

  it("uses counts without loading a panel, then follows the open panel in its own tab", function()
    assert.is_nil(package.loaded.trouble)
    press("2]q")
    assert.equals(3, vim.fn.line("."))
    press("[q")
    assert.equals(2, vim.fn.line("."))
    assert.is_nil(package.loaded.trouble)

    press(vim.g.mapleader .. "xq")
    assert.is_true(vim.wait(2000, function()
      return vim.bo.filetype == "trouble" and vim.fn.line("$") > 3
    end))
    local panel = api.nvim_get_current_win()
    local bar = require("lualine").statusline(true)
    assert.is_truthy(api.nvim_eval_statusline(bar, { maxwidth = 150 }).str:find("Qflist", 1, true))
    press("G")
    press("[q")
    assert.is_true(vim.wait(2000, function()
      return api.nvim_get_current_buf() == buf and vim.fn.line(".") == 3
    end))
    assert.equals(2, vim.fn.getqflist({ idx = 0 }).idx)

    vim.cmd("tab split")
    press("]q")
    assert.equals(3, vim.fn.getqflist({ idx = 0 }).idx)
    vim.cmd.tabclose()
    assert.is_true(api.nvim_win_is_valid(panel))
  end)

  it("leaves a replacement quickfix action alone on repeated initialization", function()
    local previous = vim.fn.maparg("]q", "n", false, true)
    local custom = function() end
    vim.keymap.set("n", "]q", custom, { desc = "Custom jump" })
    local setup = dofile("lua/plugins/trouble.lua").init
    setup()
    setup()
    local current = vim.fn.maparg("]q", "n", false, true)
    vim.fn.mapset(previous)
    assert.equals(custom, current.callback)
  end)
end)

describe("quickfix and location list columns", function()
  it("matches :cc and :ll through the panel mappings and Enter", function()
    dofile("tests/fixtures/trouble_columns.lua")
  end)
end)
