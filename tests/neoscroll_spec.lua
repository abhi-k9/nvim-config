-- Exercise the real VeryLazy mappings after the UI attaches. Counting
-- input against the final view catches repeats lost during an animation.
local rpc = dofile("tests/fixtures/embedded.lua")

describe("centered navigation", function()
  local editor
  local function eval(code)
    return rpc.eval(editor, code)
  end

  before_each(function()
    editor = rpc.start({
      vim.v.progpath,
      "--embed",
      "--headless",
      "--noplugin",
      "-i",
      "NONE",
      "-u",
      "tests/child_init.lua",
    }, { env = { NVIM_OFFLINE = "1" } })
    vim.rpcrequest(editor.id, "nvim_ui_attach", 100, 34, { rgb = true })
    assert(rpc.wait_for(editor, "return package.loaded.neoscroll ~= nil", 5000, 20))
    eval([[
      vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.tbl_map(tostring, vim.fn.range(1, 1000)))
      vim.wo.scroll = 15
      vim.cmd.normal({ args = { "401Gzz" }, bang = true })
      -- nvim_input only queues keys. A reversal can start and end at the
      -- same view, so an idle animation alone cannot acknowledge the input.
      received = 0
      vim.keymap.set("n", "<F24>", function() received = received + 1 end, { buffer = true })
    ]])
  end)

  after_each(function()
    rpc.stop(editor)
  end)

  local function settle()
    rpc.keys(editor, "<F24>")
    assert(
      rpc.wait_for(
        editor,
        [[
      if received == 1 and not require("neoscroll").is_scrolling() then
        received = 0
        return true
      end
    ]],
        5000,
        10
      ),
      "page input did not settle"
    )
  end

  -- Exercise early, mid-animation and settled input with the real UI timer.
  -- Compare the final viewport too. A reversal can land on the right line
  -- while leaving the window a few rows away from its starting position.
  for _, delay in ipairs({ 25, 70, 210 }) do
    it(("honors centered half pages %d ms apart"):format(delay), function()
      local function view()
        return eval([[return { vim.fn.line("."), vim.fn.line("w0"), vim.fn.line("w$") }]])
      end
      local start = view()
      assert.equals(401, start[1])
      local function press(keys)
        for i, key in ipairs(keys) do
          if i > 1 then vim.wait(delay) end
          rpc.keys(editor, key)
        end
        settle()
      end
      press({ "<C-d>", "<C-u>" })
      assert.same(start, view(), "down then up")
      press({ "<C-u>", "<C-d>" })
      assert.same(start, view(), "up then down")
      press({ "<C-d>", "<C-d>", "<C-d>" })
      assert.equals(446, view()[1])
    end)
  end

  it("lands on native full pages, composing pending pages with centered half pages", function()
    for _, keys in ipairs({
      "<C-f>",
      "2<C-b>",
      "<C-f><C-f><C-f>",
      "<C-b><C-f>",
      "<C-f><C-d><C-b><C-u>",
    }) do
      -- Derive the reference in this UI. Native overlap depends on window geometry.
      local expected = eval(([[
        function view()
          return { vim.fn.line("."), vim.fn.col("."), vim.fn.line("w0"), vim.fn.line("w$") }
        end
        local saved = vim.fn.winsaveview()
        local keys = %q
        vim.cmd.normal({ args = {vim.keycode((keys:gsub("(<C%%-[du]>)", "%%1zz")))}, bang = true })
        vim.cmd.redraw()
        local target = view()
        vim.fn.winrestview(saved)
        vim.cmd.redraw()
        return target
      ]]):format(keys))
      rpc.keys(editor, keys)
      settle()
      assert.same(expected, eval("return view()"), keys)
    end
  end)

  it("skips animation for native pages in large files and excluded buffers", function()
    eval([[
      vim.b.big_file = true
      vim.cmd.normal(vim.keycode("<C-f>"))
      assert(not require("neoscroll").is_scrolling() and vim.fn.line(".") > 401)
      vim.b.big_file = nil
      vim.bo.buftype = "nofile"
      vim.cmd.normal(vim.keycode("<C-b>"))
      assert(not require("neoscroll").is_scrolling())
    ]])
  end)

  it("extends rapid half pages and honors a count in Visual mode", function()
    local function land(line)
      local ready = [[return vim.fn.line(".") == %d and not require("neoscroll").is_scrolling()]]
      assert(rpc.wait_for(editor, ready:format(line), 5000, 10), "expected line " .. line)
      assert.is_true(eval([[
        local top = vim.fn.line("w0")
        vim.cmd.normal({ args = { "zz" }, bang = true })
        return top == vim.fn.line("w0")
      ]]))
    end
    rpc.keys(editor, "<C-d><C-d><C-d>")
    land(446)
    rpc.keys(editor, "v3<C-u>")
    land(443)
    assert.same(
      { "v", 446, 3 },
      eval([[return { vim.fn.mode(), vim.fn.line("v"), vim.wo.scroll }]])
    )
  end)

  it("centers a large file without starting an animation", function()
    eval([[
      vim.b.big_file = true
      vim.cmd.normal({ args = { "zt" }, bang = true })
      vim.cmd.normal(vim.keycode("<C-d>"))
      assert(not require("neoscroll").is_scrolling())
      assert(vim.fn.line(".") == 416)
      local top = vim.fn.line("w0")
      vim.cmd.normal({ args = { "zz" }, bang = true })
      assert(top == vim.fn.line("w0"))
    ]])
  end)

  it("leaves native keys and picker actions intact after loading images", function()
    eval([[
      assert(not package.loaded.snacks)
      require("snacks.image")
      assert(not package.loaded["snacks.scroll"])
      for _, key in ipairs({ "<C-d>", "<C-u>", "<C-f>", "<C-b>", "zt", "zz", "zb" }) do
        assert(vim.fn.maparg(key, "s") == "", key)
        for _, mode in ipairs({ "n", "x" }) do
          assert(vim.fn.maparg(key, mode, false, true).desc:find("Neoscroll", 1, true), key)
        end
      end
      for _, key in ipairs({ "<C-e>", "<C-y>" }) do
        assert(vim.fn.maparg(key, "n") == "", key)
      end
      require("telescope.builtin").buffers({ initial_mode = "normal", previewer = false })
      assert(vim.fn.maparg("<C-d>", "n", false, true).buffer == 1)
    ]])
  end)
end)
