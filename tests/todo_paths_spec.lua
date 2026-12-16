-- Exercise the installed providers through the configured commands and keys.
local api = vim.api
local line = "-- λ TODO: recorded at 10:20:30: UTC FIXME: later"

local function wait_for(fn)
  assert.is_true(vim.wait(5000, fn, 10))
end

describe("TODO search targets", function()
  local root, target, buffers

  local function check_jump(keyword)
    wait_for(function()
      return api.nvim_buf_get_name(0) == target
    end)
    assert.equals(line, api.nvim_get_current_line())
    assert.same({ 1, line:find(keyword, 1, true) - 1 }, api.nvim_win_get_cursor(0))
  end

  before_each(function()
    buffers = {}
    for _, buf in ipairs(api.nvim_list_bufs()) do
      buffers[buf] = true
    end
    vim.cmd.tabnew()
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    root = assert(vim.uv.fs_realpath(root))
    -- A line-oriented parser can accidentally jump to the real suffix file.
    local name = vim.fn.has("win32") == 1 and "λ [x] # %.lua" or "a:12:34:first\nsecond.lua"
    target = root .. "/" .. name
    assert.equals(0, vim.fn.writefile({ line }, target))
    assert.equals(0, vim.fn.writefile({ "-- unrelated" }, root .. "/second.lua"))
    vim.cmd.tcd({ args = { root } })
    vim.cmd.edit("second.lua")
    wait_for(function()
      return require("todo-comments.config").loaded
    end)
  end)

  after_each(function()
    if package.loaded.trouble then require("trouble").close() end
    vim.cmd("silent! cclose")
    vim.cmd("silent! lclose")
    vim.cmd("tabclose!")
    vim.fn.setqflist({}, "f")
    for _, buf in ipairs(api.nvim_list_bufs()) do
      if not buffers[buf] and api.nvim_buf_is_valid(buf) then
        api.nvim_buf_delete(buf, { force = true })
      end
    end
    vim.fn.delete(root, "rf")
  end)

  it("loads the locked fork and jumps from quickfix to the first marker", function()
    local plugin = require("lazy.core.config").plugins["todo-comments.nvim"]
    assert.equals("abhi-k9/todo-comments.nvim", plugin[1])
    local loaded = debug.getinfo(require("todo-comments.search").search, "S").source:sub(2)
    assert.equals(
      assert(vim.uv.fs_realpath(plugin.dir .. "/lua/todo-comments/search.lua")),
      vim.uv.fs_realpath(loaded)
    )
    vim.cmd.TodoQuickFix()
    wait_for(function()
      return vim.bo.buftype == "quickfix"
    end)
    assert.equals(1, #vim.fn.getqflist())
    vim.cmd.cclose()
    vim.cmd("cc 1")
    check_jump("TODO")
  end)

  it("jumps from the location list to the requested later marker", function()
    vim.cmd("TodoLocList keywords=FIXME")
    wait_for(function()
      return vim.bo.buftype == "quickfix"
    end)
    vim.cmd.lclose()
    assert.equals(1, #vim.fn.getloclist(0))
    vim.cmd("ll 1")
    check_jump("FIXME")
  end)

  it("opens the literal file with <leader>xt and Enter in Trouble", function()
    vim.cmd.normal(vim.g.mapleader .. "xt")
    wait_for(function()
      return vim.bo.filetype == "trouble" and #require("trouble").get_items("todo") == 1
    end)
    api.nvim_win_set_cursor(0, { api.nvim_buf_line_count(0), 0 })
    vim.cmd.normal(vim.keycode("<CR>"))
    check_jump("TODO")
  end)

  it("opens the literal file with <leader>fT and Telescope selection", function()
    vim.cmd.normal(vim.g.mapleader .. "fT")
    wait_for(function()
      if vim.bo.filetype ~= "TelescopePrompt" then return false end
      local entry = require("telescope.actions.state").get_selected_entry()
      return entry and entry.path == target
    end)
    require("telescope.actions").select_default(api.nvim_get_current_buf())
    check_jump("TODO")
  end)
end)
