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
    assert.equals(1, vim.fn.maparg("q", "n", false, true).buffer)
    press("q")
    assert.is_false(api.nvim_win_is_valid(diff))
    assert.equals(tree, api.nvim_get_current_win())
    local close_tree = vim.fn.maparg("q", "n", false, true).callback
    api.nvim_exec_autocmds(
      "FileType",
      { group = "user_close_with_q", buf = api.nvim_get_current_buf() }
    )
    assert.equals(close_tree, vim.fn.maparg("q", "n", false, true).callback)
    press("q")
    assert.equals(source, api.nvim_get_current_win())
    assert.is_true(vim.bo[buf].modified)
    assert.same(original, contents())
    assert.equals("", vim.fn.reg_recording())
  end)
end)
