describe("jumplist picker presentation", function()
  it("retains history positions and full text, and opens the exact byte column", function()
    require("lazy.core.loader").load("telescope.nvim", { cmd = "jumplist test" })
    local previous, getjumplist = vim.api.nvim_get_current_win(), vim.fn.getjumplist
    local buf = vim.api.nvim_create_buf(true, false)
    local disk_path = vim.fn.tempname() .. ".txt"
    vim.fn.writefile({ "only one line" }, disk_path)
    local unloaded = vim.fn.bufadd(disk_path)
    local path = vim.fn.tempname() .. "-long directory-name/source.lua"
    local line = "雪é" .. string.rep("long text | ", 30) .. "end"
    vim.api.nvim_buf_set_name(buf, path)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { line, "second line" })
    vim.fn.getjumplist = function()
      return {
        {
          { bufnr = buf, lnum = 1, col = 5 },
          { bufnr = 999999, lnum = 1, col = 0 },
          { bufnr = buf, lnum = 2, col = 0 },
          { bufnr = buf, lnum = 7, col = 0 },
          { bufnr = unloaded, lnum = 2, col = 0 },
        },
        3,
      }
    end
    local prompt
    local ok, err = pcall(function()
      vim.cmd.normal(vim.g.mapleader .. "fj")
      assert.equals("TelescopePrompt", vim.bo.filetype)
      prompt = vim.api.nvim_get_current_buf()
      local picker = require("telescope.actions.state").get_current_picker(prompt)
      assert.is_true(vim.wait(1000, function()
        return picker.manager and picker.manager:num_results() == 3
      end))
      assert.is_true(picker.wrap_results)
      assert.equals("vertical", picker.layout_strategy)
      local entries = {}
      for entry in picker.manager:iter() do
        entries[#entries + 1] = entry
      end
      assert.matches("^#5 ", entries[1].display)
      assert.matches("^#3 ", entries[2].display)
      assert.matches("^#1 ", entries[3].display)
      assert.is_truthy(entries[3].display:find(line, 1, true))
      assert.equals(path, entries[3].filename)
      assert.is_false(vim.api.nvim_buf_is_loaded(unloaded))
      picker:set_selection(0)
      require("telescope.actions").select_default(prompt)
      assert.equals(prompt, vim.api.nvim_get_current_buf())
      picker:set_selection(2)
      require("telescope.actions").select_default(prompt)
      prompt = nil
      assert.equals(buf, vim.api.nvim_get_current_buf())
      assert.same({ 1, 5 }, vim.api.nvim_win_get_cursor(0))
    end)
    vim.fn.getjumplist = getjumplist
    vim.fn.delete(disk_path)
    vim.api.nvim_buf_delete(unloaded, { force = true })
    if prompt and vim.api.nvim_buf_is_valid(prompt) then
      require("telescope.actions").close(prompt)
    end
    if vim.api.nvim_win_is_valid(previous) then vim.api.nvim_set_current_win(previous) end
    vim.api.nvim_buf_delete(buf, { force = true })
    assert.is_true(ok, err)
  end)
  it("keeps another split untouched when the history picker's origin closes", function()
    require("lazy").load({ plugins = { "telescope.nvim" } })
    local survivor = vim.api.nvim_get_current_win()
    local original = vim.api.nvim_win_get_buf(survivor)
    vim.cmd("new")
    local origin = vim.api.nvim_get_current_win()
    local target = vim.api.nvim_get_current_buf()
    local getjumplist = vim.fn.getjumplist
    vim.fn.getjumplist = function()
      return { { { bufnr = target, lnum = 1, col = 0 } }, 1 }
    end
    local prompt
    local ok, err = pcall(function()
      vim.cmd.normal(vim.g.mapleader .. "fj")
      assert.equals("TelescopePrompt", vim.bo.filetype)
      prompt = vim.api.nvim_get_current_buf()
      local picker = require("telescope.actions.state").get_current_picker(prompt)
      assert.is_true(vim.wait(1000, function()
        return picker.manager and picker.manager:num_results() == 1
      end))
      vim.api.nvim_win_close(origin, false)
      require("telescope.actions").select_default(prompt)
      assert.equals(original, vim.api.nvim_win_get_buf(survivor))
      assert.equals(prompt, vim.api.nvim_get_current_buf())
    end)
    vim.fn.getjumplist = getjumplist
    if prompt and vim.api.nvim_buf_is_valid(prompt) then
      require("telescope.actions").close(prompt)
    end
    if vim.api.nvim_win_is_valid(origin) then vim.api.nvim_win_close(origin, true) end
    vim.api.nvim_buf_delete(target, { force = true })
    assert.is_true(ok, tostring(err))
  end)

  it("formats each history path once per request, including after a rename", function()
    require("lazy.core.loader").load("telescope.nvim", { cmd = "history test" })
    local api = vim.api
    local previous, buf = api.nvim_get_current_buf(), api.nvim_create_buf(true, false)
    api.nvim_set_current_buf(buf)
    local changes, modify = vim.fn.getchangelist, vim.fn.fnamemodify
    local pickers = require("telescope.pickers")
    local new, entries = pickers.new
    -- Stop before preview or rendering adds unrelated path lookups.
    pickers.new = function(_, spec)
      entries = spec.finder.results
      return { find = function() end }
    end
    vim.fn.getchangelist = function()
      return { { { lnum = 1, col = 0 }, { lnum = 1, col = 1 } }, 2 }
    end
    local ok, err = pcall(function()
      for _ = 1, 2 do
        api.nvim_buf_set_name(buf, vim.fn.tempname())
        local name, count = api.nvim_buf_get_name(buf), 0
        vim.fn.fnamemodify = function(path, mod)
          if path == name and mod == ":." then count = count + 1 end
          return modify(path, mod)
        end
        vim.cmd.normal(vim.g.mapleader .. "fC")
        assert.equals(2, #entries)
        assert.equals(name, entries[1].filename)
        assert.equals(name, entries[2].filename)
        assert.equals(1, count)
      end
    end)
    vim.fn.getchangelist, vim.fn.fnamemodify, pickers.new = changes, modify, new
    api.nvim_set_current_buf(previous)
    api.nvim_buf_delete(buf, { force = true })
    assert.is_true(ok, tostring(err))
  end)

  it("searches current-buffer changes and opens the exact byte column", function()
    require("lazy.core.loader").load("telescope.nvim", { cmd = "jumplist test" })
    local previous, getchangelist = vim.api.nvim_get_current_win(), vim.fn.getchangelist
    local buf = vim.api.nvim_create_buf(true, false)
    local path = vim.fn.tempname() .. "-long directory-name/source.lua"
    local line = string.rep("long text | ", 30) .. "end"
    vim.api.nvim_buf_set_name(buf, path)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { line, "second line" })
    vim.fn.getchangelist = function(source)
      assert.equals(buf, source)
      return {
        {
          { lnum = 1, col = 5 },
          { lnum = 2, col = 0 },
        },
        3,
      }
    end
    vim.api.nvim_set_current_buf(buf)
    local prompt
    local ok, err = pcall(function()
      vim.cmd.normal(vim.g.mapleader .. "fC")
      assert.equals("TelescopePrompt", vim.bo.filetype)
      prompt = vim.api.nvim_get_current_buf()
      local picker = require("telescope.actions.state").get_current_picker(prompt)
      assert.is_true(vim.wait(1000, function()
        return picker.manager and picker.manager:num_results() == 2
      end))
      assert.is_true(picker.wrap_results)
      assert.equals("vertical", picker.layout_strategy)
      local entries = {}
      for entry in picker.manager:iter() do
        entries[#entries + 1] = entry
      end
      assert.matches("^#2 ", entries[1].display)
      assert.matches("^#1 ", entries[2].display)
      assert.is_truthy(entries[2].display:find(line, 1, true))
      assert.equals(path, entries[2].filename)
      picker:set_selection(1)
      require("telescope.actions").select_default(prompt)
      prompt = nil
      assert.equals(buf, vim.api.nvim_get_current_buf())
      assert.same({ 1, 5 }, vim.api.nvim_win_get_cursor(0))
    end)
    vim.fn.getchangelist = getchangelist
    if prompt and vim.api.nvim_buf_is_valid(prompt) then
      require("telescope.actions").close(prompt)
    end
    if vim.api.nvim_win_is_valid(previous) then vim.api.nvim_set_current_win(previous) end
    vim.api.nvim_buf_delete(buf, { force = true })
    assert.is_true(ok, err)
  end)
end)

describe("change history across files", function()
  it("includes other files, skips special buffers and preserves per-file positions", function()
    require("lazy").load({ plugins = { "telescope.nvim" } })
    local original, previous = vim.fn.getchangelist, vim.api.nvim_get_current_buf()
    local first, second, special =
      vim.api.nvim_create_buf(true, false),
      vim.api.nvim_create_buf(true, false),
      vim.api.nvim_create_buf(true, true)
    local stale = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_lines(first, 0, -1, false, { "first edit" })
    vim.api.nvim_buf_set_lines(second, 0, -1, false, { "other edit" })
    vim.api.nvim_set_current_buf(first)
    vim.fn.getchangelist = function(buf)
      if buf == first or buf == second or buf == special or buf == stale then
        return { { { lnum = 1, col = 2 } }, 1 }
      end
      return { {}, 0 }
    end
    local prompt
    local ok, err = pcall(function()
      vim.cmd.normal(vim.g.mapleader .. "fE")
      assert.equals("TelescopePrompt", vim.bo.filetype)
      prompt = vim.api.nvim_get_current_buf()
      local picker = require("telescope.actions.state").get_current_picker(prompt)
      assert.is_true(vim.wait(1000, function()
        return picker.manager and picker.manager:num_results() == 3
      end))
      local entries = {}
      for entry in picker.manager:iter() do
        entries[#entries + 1] = entry
      end
      assert.equals(first, entries[1].bufnr)
      assert.equals(stale, entries[2].bufnr)
      assert.equals(second, entries[3].bufnr)
      assert.matches("^#1 ", entries[1].display)
      assert.matches("^#1 ", entries[2].display)
      picker:set_selection(1)
      -- A renamed buffer still has a valid number and line.
      vim.api.nvim_buf_set_name(stale, vim.fn.tempname() .. "-renamed.txt")
      require("telescope.actions").select_default(prompt)
      assert.equals(prompt, vim.api.nvim_get_current_buf())
      -- Wiping a different selected target while the picker is open must
      -- leave the picker usable for the next selection.
      vim.api.nvim_buf_delete(stale, { force = true })
      require("telescope.actions").select_default(prompt)
      assert.equals(prompt, vim.api.nvim_get_current_buf())
      picker:set_selection(2)
      require("telescope.actions").select_default(prompt)
      prompt = nil
      assert.equals(second, vim.api.nvim_get_current_buf())
      assert.same({ 1, 2 }, vim.api.nvim_win_get_cursor(0))
    end)
    vim.fn.getchangelist = original
    if prompt and vim.api.nvim_buf_is_valid(prompt) then
      require("telescope.actions").close(prompt)
    end
    vim.api.nvim_set_current_buf(previous)
    for _, buf in ipairs({ first, second, special, stale }) do
      if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_delete(buf, { force = true }) end
    end
    assert.is_true(ok, err)
  end)
end)
