describe("buffer menu actions from a floating file preview", function()
  local function with_preview(check)
    local api = vim.api
    local main = api.nvim_get_current_win()
    local target = api.nvim_create_buf(true, false)
    api.nvim_buf_set_name(target, vim.fn.tempname())
    local preview = api.nvim_create_buf(false, false)
    vim.bo[preview].bufhidden = "wipe"
    api.nvim_buf_set_lines(preview, 0, -1, false, { "preview contents" })
    vim.bo[preview].modified = false
    local win = api.nvim_open_win(preview, true, {
      relative = "editor",
      row = 1,
      col = 1,
      width = 30,
      height = 4,
      style = "minimal",
    })
    local ok, err = pcall(function()
      _G.nvim_bufferline()
      local opts = require("bufferline.config").get().options
      opts.right_mouse_command(target, "cursor")
      check(target, win, main)
      assert.equals(preview, api.nvim_win_get_buf(win))
      assert.same({ "preview contents" }, api.nvim_buf_get_lines(preview, 0, -1, false))
    end)
    api.nvim_set_current_win(main)
    if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
    if api.nvim_buf_is_valid(target) then api.nvim_buf_delete(target, { force = true }) end
    assert.is_true(ok, tostring(err))
  end

  it("pins the clicked buffer without replacing the focused preview", function()
    with_preview(function(target, win)
      vim.fn.maparg("6", "n", false, true).callback()
      assert.is_true(vim.wait(1000, function()
        return require("bufferline").is_pinned(target)
      end))
      assert.equals(win, vim.api.nvim_get_current_win())
    end)
  end)

  it("keeps the selected tab in the file window when closing others", function()
    with_preview(function(target, _, main)
      vim.fn.maparg("8", "n", false, true).callback()
      assert.is_true(vim.wait(1000, function()
        return vim.api.nvim_get_current_buf() == target
      end))
      assert.equals(main, vim.api.nvim_get_current_win())
    end)
  end)
end)
