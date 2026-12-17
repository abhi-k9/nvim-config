describe("native snippets on first use", function()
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
      "tests/child_init.lua",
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
      assert(plugins["friendly-snippets"]._.loaded)
    ]],
      extension,
      line
    )
  end

  local function accept_snippet(prefix)
    keys("i")
    eventually([[return vim.fn.mode() == "i"]])
    keys(prefix)
    -- Select by source and label so an LSP or buffer-word fallback cannot pass.
    eventually(([[
      local cmp = require("blink.cmp")
      for i, item in ipairs(cmp.get_items() or {}) do
        if item.source_id == "snippets" and item.label == %q then
          return cmp.accept({ index = i })
        end
      end
      return false
    ]]):format(prefix))
  end

  for _, case in ipairs({
    { ".c", "for", "for (;;) {" },
    { ".py", "lc", "[value for value in iterable]" },
    { ".js", "apa", "await Promise.all(value)" },
    { ".ts", "iface", "interface name {" },
  }) do
    it("accepts a collection snippet on first use in " .. case[1], function()
      open_source(case[1], "")
      accept_snippet(case[2])
      eventually(("return vim.fn.getline(1) == %q and vim.snippet.active()"):format(case[3]))
    end)
  end

  it("accepts a Python assertion with an optional nested message", function()
    open_source(".py", "")
    accept_snippet("ase")
    eventually([[
      return vim.fn.getline(1) == "self.assertEqual(expected, actual, 'message')"
        and vim.snippet.active() and vim.fn.mode() == "s"
    ]])
    keys("left<Tab>")
    eventually(
      [[return vim.fn.mode() == "s" and vim.fn.getline(1):find("left, actual", 1, true) ~= nil]]
    )
    keys("right<Tab>")
    eventually(
      [[return vim.fn.mode() == "s" and vim.fn.getline(1):find("left, right", 1, true) ~= nil]]
    )
    local message = eval("return vim.fn.col('.')")
    keys("<S-Tab>")
    eventually([[return vim.fn.mode() == "s" and vim.fn.col(".") < ]] .. message)
    keys("other<Tab>")
    eventually(
      [[return vim.fn.mode() == "s" and vim.fn.getline(1):find("left, other", 1, true) ~= nil]]
    )
    keys("<BS>")
    eventually([[return vim.fn.getline(1) == "self.assertEqual(left, other)"]])
  end)

  it("cancels the first menu without expanding a snippet", function()
    open_source(".lua", "")
    keys("i")
    eventually([[return vim.fn.mode() == "i"]])
    keys("ll")
    eventually([[return require("blink.cmp").is_visible()]])
    keys("<C-e>")
    eventually([[return not require("blink.cmp").is_visible()]])
    assert.equals("ll", eval("return vim.fn.getline(1)"))
    assert.is_false(eval("return vim.snippet.active()"))
  end)

  it("expands the friendly-snippets C++ starter on first insertion", function()
    open_source(".cpp", "")
    accept_snippet("st")
    eventually([[
      return vim.fn.getline(1) == "#include <iostream>"
        and vim.fn.getline(3):find("int main", 1, true) == 1 and vim.snippet.active()
    ]])
  end)

  it("releases Lua placeholders on Escape so the next Tab indents", function()
    open_source(".lua", "")
    accept_snippet("ll")
    eventually([[return vim.fn.getline(1) == "local varName = value" and vim.snippet.active()]])
    keys("<Esc>")
    eventually([[return vim.fn.mode() == "n" and not vim.snippet.active()]])
    keys("o<Tab>next")
    eventually([[return vim.fn.getline(2):match("^%s+next$") ~= nil]])
    assert.equals("local varName = value", eval("return vim.fn.getline(1)"))
  end)

  it("navigates and undoes one indented Lua annotation through the real mapping", function()
    open_source(".lua", "do")
    local source = {
      "do",
      "  local choose = function(",
      "    value, ...",
      "  )",
      "    if value then return value else return nil end",
      "  end",
      "end",
    }
    eval(
      [[
      vim.api.nvim_buf_set_lines(0, 0, -1, false, ...)
      vim.api.nvim_win_set_cursor(0, { 3, 4 })
    ]],
      source
    )
    keys("<Space>cd")
    local function selected(row)
      eventually(
        ("return vim.snippet.active() and vim.fn.mode() == 's' and vim.fn.line('.') == %d"):format(
          row
        )
      )
    end
    selected(2)
    assert.same({
      "  --- [TODO:description]",
      "  ---@param value [TODO:parameter]",
      "  ---@vararg [TODO:varargs]",
      "  ---@return [TODO:return]",
    }, eval("return vim.api.nvim_buf_get_lines(0, 1, 5, false)"))
    for _, row in ipairs({ 3, 4, 5 }) do
      keys("<Tab>")
      selected(row)
    end
    keys("<S-Tab>")
    selected(4)
    keys("<Esc>")
    eventually([[return vim.fn.mode() == "n" and not vim.snippet.active()]])
    keys("u")
    eventually([[return vim.fn.line("$") == 7]])
    assert.same(source, eval("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"))
  end)

  it("can generate Doxygen and jump through placeholders before the first insertion", function()
    -- Neovim ships the C parser, so this exercises the real generator offline.
    open_source(".c", "int twice(int number) { return number * 2; }")
    keys("<Space>cd")
    eventually([[
      return vim.fn.search("@param number", "nw") > 0 and vim.snippet.active({ direction = 1 })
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
