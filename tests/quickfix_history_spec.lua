describe("quickfix history", function()
  local api = vim.api
  local win, buf, prompt
  before_each(function()
    win = api.nvim_get_current_win()
    buf = api.nvim_get_current_buf()
    vim.fn.setqflist({}, "f")
  end)
  after_each(function()
    if prompt and api.nvim_buf_is_valid(prompt) then require("telescope.actions").close(prompt) end
    prompt = nil
    vim.cmd.cclose()
    vim.fn.setqflist({}, "f")
    vim.fn.setloclist(win, {}, "f")
  end)
  local function history()
    api.nvim_feedkeys(" xh", "mx", false)
  end
  it("keeps an empty history closed", function()
    history()
    assert.equals(win, api.nvim_get_current_win())
  end)
  it("activates the selected ID without replacing titles, indices or location lists", function()
    local items =
      { { bufnr = buf, lnum = 1, text = "first" }, { bufnr = buf, lnum = 1, text = "second" } }
    vim.fn.setloclist(win, items, " ")
    local loc = vim.fn.getloclist(win, { id = 0, idx = 0 })
    vim.fn.setqflist({}, " ", { title = "original", items = items, idx = 2 })
    local fields = { id = 0, idx = 0, title = 0 }
    local first = vim.fn.getqflist(fields)
    vim.fn.setqflist({}, " ", { title = "next", items = items })
    history()
    prompt = api.nvim_get_current_buf()
    local picker = require("telescope.actions.state").get_current_picker(prompt)
    assert(vim.wait(2000, function()
      return picker.manager and picker.manager:num_results() == 2
    end))
    for i = 1, 2 do
      if picker.manager:get_entry(i).id == first.id then picker:set_selection(picker:get_row(i)) end
    end
    api.nvim_feedkeys(vim.keycode("<C-q>"), "mx", false)
    assert.same(first, vim.fn.getqflist(fields))
    assert.same(loc, vim.fn.getloclist(win, { id = 0, idx = 0 }))
    assert.equals("quickfix", vim.bo.buftype)
  end)
  it("browses a previous list with a missing file without activating it", function()
    local file = vim.fn.tempname()
    vim.fn.writefile({ "before" }, file)
    vim.fn.setqflist(
      {},
      " ",
      { title = "saved", items = { { filename = file, lnum = 1, text = "old row" } } }
    )
    vim.fn.delete(file)
    history()
    prompt = api.nvim_get_current_buf()
    local state = require("telescope.actions.state")
    assert(vim.wait(2000, function()
      return state.get_current_picker(prompt):get_selection() ~= nil
    end))
    vim.fn.setqflist(
      {},
      " ",
      { title = "active", items = { { bufnr = buf, lnum = 1, text = "new row" } } }
    )
    local active = vim.fn.getqflist({ id = 0 })
    api.nvim_feedkeys(vim.keycode("<CR>"), "mx", false)
    local next_prompt = api.nvim_get_current_buf()
    assert.are_not.equal(next_prompt, prompt)
    prompt = next_prompt
    local picker = state.get_current_picker(prompt)
    assert(vim.wait(2000, function()
      return picker.manager and picker.manager:num_results() == 1
    end))
    assert.equals("old row", picker.manager:get_entry(1).text)
    assert.same(active, vim.fn.getqflist({ id = 0 }))
  end)
  it("never activates a replacement at the same history number", function()
    local rows = { { bufnr = buf, lnum = 1, text = "row" } }
    vim.fn.setqflist(rows, " ")
    history()
    prompt = api.nvim_get_current_buf()
    assert(vim.wait(2000, function()
      return require("telescope.actions.state").get_current_picker(prompt):get_selection() ~= nil
    end))
    vim.fn.setqflist({}, "f")
    vim.fn.setqflist(rows, " ")
    api.nvim_feedkeys(vim.keycode("<C-q>"), "mx", false)
    assert.equals(win, api.nvim_get_current_win())
  end)
end)
