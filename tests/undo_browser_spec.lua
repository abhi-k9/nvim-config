local api = vim.api
local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), "xt", false)
end

describe("undo browser", function()
  local buf, columns, lines
  before_each(function()
    columns, lines = vim.o.columns, vim.o.lines
    vim.o.columns, vim.o.lines = 150, 45
    buf = api.nvim_create_buf(true, false)
    api.nvim_set_current_buf(buf)
  end)

  after_each(function()
    if package.loaded["atone.core"] then require("atone.core").close() end
    if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    vim.o.columns, vim.o.lines = columns, lines
  end)

  it("does not load Atone or claim q from a matching scratch filetype", function()
    local loaded = package.loaded.atone
    local scratch = api.nvim_create_buf(false, true)
    api.nvim_set_current_buf(scratch)
    local before = vim.fn.maparg("q", "n", false, true)
    vim.bo[scratch].filetype = "atone"
    local after = vim.fn.maparg("q", "n", false, true)
    api.nvim_buf_delete(scratch, { force = true })
    assert.same(before, after)
    assert.equals(loaded, package.loaded.atone)
  end)

  it("ignores an ordinary buffer even if its filetype matches the panel", function()
    local q = vim.fn.maparg("q", "n", false, true)
    vim.bo[buf].filetype = "atone"
    vim.bo[buf].filetype = "text"
    assert.same(q, vim.fn.maparg("q", "n", false, true))
    assert.is_true(vim.bo[buf].buflisted)
  end)

  it("leaves user mappings and other views of the same draft intact", function()
    local user_q = function() end
    vim.keymap.set("n", "q", user_q, { buf = buf, desc = "Custom action" })
    press("iroot<C-g>u-draft<Esc>")
    local first = api.nvim_get_current_win()
    vim.cmd("tab split")
    local second = api.nvim_get_current_win()
    for _ = 1, 2 do
      press(vim.g.mapleader .. "u")
      local tree = api.nvim_get_current_win()
      press("jgd")
      local diff = api.nvim_get_current_win()
      assert.are_not.equal(tree, diff)
      press("q")
      assert.is_false(api.nvim_win_is_valid(diff))
      assert.equals(tree, api.nvim_get_current_win())
      press("<F1>q")
      assert.equals(tree, api.nvim_get_current_win())
      press("q")
      assert.equals(second, api.nvim_get_current_win())
      assert.equals(user_q, vim.fn.maparg("q", "n", false, true).callback)
      assert.equals(buf, api.nvim_win_get_buf(first))
      assert.is_true(vim.bo[buf].modified)
      assert.equals("root-draft", api.nvim_get_current_line())
    end
    vim.cmd.tabclose()
    assert.equals(first, api.nvim_get_current_win())
  end)

  it("keeps a user replacement when the centered preview is reopened", function()
    press("iroot<C-g>u-draft<Esc>")
    press(vim.g.mapleader .. "u")
    local tree = api.nvim_get_current_win()
    press("jgd")
    local preview = api.nvim_get_current_buf()
    local user_q = function() end
    vim.keymap.set("n", "q", user_q, { buf = preview })
    vim.cmd.close()
    assert.equals(tree, api.nvim_get_current_win())
    press("gd")
    assert.equals(preview, api.nvim_get_current_buf())
    assert.equals(user_q, vim.fn.maparg("q", "n", false, true).callback)
    vim.keymap.del("n", "q", { buf = preview })
    vim.cmd.close()
    press("q")
  end)

  it("dismisses the centered diff, then the tree, without applying a preview", function()
    press("iroot<C-g>u-draft<Esc>")
    local source = api.nvim_get_current_win()
    local function contents()
      return api.nvim_buf_get_lines(buf, 0, -1, false)
    end
    local original = contents()
    press(vim.g.mapleader .. "u")
    local tree = api.nvim_get_current_win()
    assert.are_not.equal(source, tree)
    press("jgd")
    local diff = api.nvim_get_current_win()
    assert.are_not.equal("", api.nvim_win_get_config(diff).relative)
    assert.equals("atone", vim.bo.filetype)
    local preview = api.nvim_get_current_buf()
    assert.equals(1, vim.fn.maparg("q", "n", false, true).buffer)
    press("q")
    assert.is_false(api.nvim_win_is_valid(diff))
    -- The plugin keeps the preview buffer for the next gd.
    if api.nvim_buf_is_valid(preview) then
      for _, map in ipairs(api.nvim_buf_get_keymap(preview, "n")) do
        assert.are_not.equal("q", map.lhs)
      end
    end
    assert.equals(tree, api.nvim_get_current_win())
    local close_tree = vim.fn.maparg("q", "n", false, true).callback
    api.nvim_exec_autocmds("FileType", { buf = api.nvim_get_current_buf() })
    assert.equals(close_tree, vim.fn.maparg("q", "n", false, true).callback)
    press("q")
    assert.equals(source, api.nvim_get_current_win())
    assert.is_true(vim.bo[buf].modified)
    assert.same(original, contents())
    assert.equals("", vim.fn.reg_recording())
  end)
end)
