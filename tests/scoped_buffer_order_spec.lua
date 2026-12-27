-- Drive the shipped mappings and compare the actual UI row with the IDs
-- offered by BufferLineSelect. Each start uses the same disposable project.
local rpc = dofile("tests/fixtures/embedded.lua")

describe("tab-local buffer order", function()
  local root, editor

  local function eval(code, ...)
    return rpc.eval(editor, code, ...)
  end

  local function start()
    editor = rpc.start({
      vim.v.progpath,
      "--embed",
      "--noplugin",
      "-n",
      "-i",
      "NONE",
      "-u",
      vim.fs.abspath("tests/child_init.lua"),
      "-c",
      [[lua local cfg = require("auto-session.config")
        cfg.root_dir = vim.fn.getcwd() .. "/sessions/"
        cfg.auto_save, cfg.auto_restore = false, false]],
    }, { cwd = root, env = { NVIM_OFFLINE = "1" } })
    vim.rpcrequest(editor.id, "nvim_ui_attach", 180, 32, { rgb = true })
    assert(rpc.wait_for(editor, "return vim.v.vim_did_enter == 1", 5000, 10))
  end

  local function press(keys, current)
    rpc.keys(editor, keys)
    assert(
      rpc.wait_for(editor, ("return vim.fn.expand('%%:t') == '%s.txt'"):format(current), 3000, 10),
      keys
    )
    assert.equals("contents of " .. current, eval("return vim.api.nvim_get_current_line()"))
  end

  local function check(order)
    local actual = eval([[
      vim.cmd("redraw!")
      local cells = {}
      for i = 1, vim.o.columns do cells[i] = vim.fn.screenstring(1, i) end
      local names = {}
      for name in table.concat(cells):gmatch("([a-z])%.txt") do names[#names + 1] = name end
      return table.concat(names)
    ]])
    assert.equals(order, actual)
    local result = eval(
      [[
      local order = ...
      local expected = {}
      for name in order:gmatch(".") do
        expected[#expected + 1] = vim.fn.bufnr(name .. ".txt")
      end
      local function ids(items)
        return vim.tbl_map(function(item) return item.id end, items)
      end
      local original, offered = vim.ui.select
      vim.ui.select = function(items, _, select)
        offered = ids(items)
        select(nil)
      end
      vim.cmd.BufferLineSelect()
      vim.ui.select = original
      return { expected, ids(require("bufferline").get_elements().elements), offered }
    ]],
      order
    )
    assert.same(result[1], result[2])
    assert.same(result[1], result[3])
    return result[1]
  end

  before_each(function()
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    for name in ("abcxyz"):gmatch(".") do
      vim.fn.writefile({ "contents of " .. name }, root .. "/" .. name .. ".txt")
    end
    start()
    press(":edit a.txt<CR>:edit b.txt<CR>:edit c.txt<CR>", "c")
    check("abc")
    press("[B", "c")
    check("acb")
  end)

  after_each(function()
    rpc.stop(editor)
    vim.fn.delete(root, "rf")
  end)

  it("keeps independent strips, jumps and pick targets across tab switches", function()
    press(":tabnew x.txt<CR>:edit y.txt<CR>:edit z.txt<CR>", "z")
    check("xyz")
    press("[B", "z")
    check("xzy")
    press("gT", "c")
    check("acb")
    press("<Space>3", "b")
    press("<Space>bs2<CR>", "c")
    press("<Space>3", "b")
    press("<Space>bjc", "c")
    press("]B", "c")
    check("abc")
    press("gt", "z")
    check("xzy")
    press("<Space>bJy", "z")
    check("xz")
  end)

  it("restores different permutations of shared IDs in a fresh AutoSession process", function()
    local ids = check("acb")
    press(":tabnew a.txt<CR>:edit b.txt<CR>:edit c.txt<CR>", "c")
    check("abc")
    press("<Space>1", "a")
    press("]B", "a")
    assert.same({ ids[3], ids[1], ids[2] }, check("bac"))
    press("gT<Space>2", "c")
    check("acb")
    press(":edit x.txt<CR><Space>bp", "x")
    check("xacb")
    eval([[require("lazy").reload({plugins = {"bufferline.nvim"}})]])
    check("xacb")
    assert.is_true(eval([[return require('bufferline').is_pinned(0)]]))
    press(":tabmove<CR>", "x")
    assert.is_true(eval([[return require("auto-session").save_session("ordered")]]))
    rpc.quit(editor)
    start()
    assert.is_true(eval([[
      for _ = 1, 10 do vim.api.nvim_create_buf(false, true) end
      return require("auto-session").restore_session("ordered")
    ]]))
    local restored = check("xacb")
    assert.are_not.equal(ids[1], restored[2])
    assert.is_true(eval([[return require("bufferline").is_pinned(...)]], restored[1]))
    press("gT<Space>1", "b")
    assert.same({ restored[4], restored[2], restored[3] }, check("bac"))
    press("gt<Space>3", "c")
    check("xacb")
  end)
end)
