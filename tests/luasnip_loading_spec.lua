describe("first use of LuaSnip", function()
  local editor

  local function eval(code, ...)
    return vim.rpcrequest(editor, "nvim_exec_lua", code, { ... })
  end

  local function keys(input)
    vim.rpcrequest(editor, "nvim_input", input)
  end

  local function eventually(code)
    assert.is_true(
      vim.wait(5000, function()
        return eval(code)
      end),
      code
    )
  end

  before_each(function()
    editor = vim.fn.jobstart({
      vim.v.progpath,
      "--embed",
      "--headless",
      "--noplugin",
      -- Exercise completion offline, including on runners without the native matcher.
      "--cmd",
      "lua vim.opt.rtp:prepend(vim.fn.stdpath('config')); require('config.tooling').blink_implementation = function() return 'lua' end",
      "-i",
      "NONE",
      "-u",
      "scoper.nvim/tests/child_init.lua",
    }, { rpc = true })
  end)

  after_each(function()
    vim.fn.jobstop(editor)
    vim.fn.jobwait({ editor }, 5000)
  end)

  local function open_source(extension, line)
    eval(
      [[
      local extension, line = ...
      -- Isolate the snippet menu from any system clangd attaching mid-test.
      vim.lsp.enable("clangd", false)
      local path = vim.fn.tempname() .. extension
      vim.fn.writefile({ line }, path)
      vim.cmd.edit({ args = { path } })
      local plugins = require("lazy.core.config").plugins
      assert(plugins["blink.cmp"]._.loaded)
      assert(vim.lsp.config["*"].capabilities.textDocument.completion.completionItem.snippetSupport)
      assert(not plugins.LuaSnip._.loaded)
      assert(not plugins["friendly-snippets"]._.loaded)
    ]],
      extension,
      line
    )
  end

  it("supports Vimscript callers before the first insertion", function()
    open_source(".cpp", "")
    eval([[
      vim.fn["luasnip#expandable"]()
      assert(require("lazy.core.config").plugins.LuaSnip._.loaded)
    ]])
  end)

  it("offers C++ snippets on the first insertion", function()
    open_source(".cpp", "")
    keys("i")
    eventually([[return vim.fn.mode() == "i" and package.loaded.luasnip ~= nil]])
    keys("st")
    eventually([[
      for _, item in ipairs(require("blink.cmp").get_items() or {}) do
        if item.source_id == "snippets" and item.label == "st" then return true end
      end
      return false
    ]])
  end)

  it("can generate Doxygen and jump through placeholders before the first insertion", function()
    -- Neovim ships the C parser, so this exercises the real generator offline.
    open_source(".c", "int twice(int number) { return number * 2; }")
    keys("<Space>cd")
    eventually([[
      return package.loaded.luasnip ~= nil
        and vim.fn.search("@param number", "nw") > 0
        and require("luasnip").locally_jumpable(1)
    ]])
    keys("Doubles the input.")
    eventually([[return vim.fn.getline(2):find("Doubles the input.", 1, true) ~= nil]])
    local first = eval("return vim.api.nvim_win_get_cursor(0)")
    keys("<Tab>")
    eventually("return vim.api.nvim_win_get_cursor(0)[1] > " .. first[1])
    keys("<S-Tab>")
    eventually("return vim.api.nvim_win_get_cursor(0)[1] == " .. first[1])
  end)
end)
