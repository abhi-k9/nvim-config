-- Use the locked providers. In particular, Telescope computes entry.path
-- lazily and may simplify a symlink parent before Trouble sees it.
local api = vim.api

local function wait_for(fn)
  assert.is_true(vim.wait(4000, fn, 10))
end

local function results(mode, count)
  local items
  wait_for(function()
    if vim.bo.filetype ~= "trouble" then return false end
    items = require("trouble").get_items(mode)
    return #items == count
  end)
  return items
end

local function jump(key, text, col)
  api.nvim_win_set_cursor(0, { api.nvim_buf_line_count(0), 0 })
  vim.cmd.normal(vim.keycode(key))
  wait_for(function()
    return vim.bo.filetype ~= "trouble"
  end)
  assert.equals(text, api.nvim_get_current_line())
  assert.same({ 2, col }, api.nvim_win_get_cursor(0))
end

describe("literal Trouble results from installed providers", function()
  local root, literal, expanded, original_tag, buffers
  local function write(relative, text)
    local path = root .. "/" .. relative
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    assert.equals(0, vim.fn.writefile({ "-- first", text }, path))
    return path
  end

  before_each(function()
    original_tag = vim.env.FORK_TAG
    vim.env.FORK_TAG = "expanded"
    buffers = {}
    for _, buf in ipairs(api.nvim_list_bufs()) do
      buffers[buf] = true
    end
    vim.cmd.tabnew()
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    root = assert(vim.uv.fs_realpath(root))
    literal = write("$FORK_TAG/marker.lua", "-- TODO: literal")
    expanded = write("expanded/marker.lua", "-- TODO: expanded")
    vim.cmd.tcd({ args = { root } })
  end)

  after_each(function()
    if package.loaded.trouble then require("trouble").close() end
    vim.cmd("tabclose!")
    vim.fn.setqflist({}, "f")
    for _, buf in ipairs(api.nvim_list_bufs()) do
      if not buffers[buf] and api.nvim_buf_is_valid(buf) then
        api.nvim_buf_delete(buf, { force = true })
      end
    end
    vim.env.FORK_TAG = original_tag
    vim.fn.delete(root, "rf")
  end)

  it("shows both ripgrep TODO hits and follows the literal one", function()
    vim.cmd.edit("expanded/marker.lua")
    local ready = false
    vim.schedule(function()
      ready = true
    end)
    wait_for(function()
      return ready
    end)
    vim.cmd.normal(vim.g.mapleader .. "xt")
    local items = results("todo", 2)
    assert.equals(expanded, items[1].filename)
    assert.equals(literal, items[2].filename)
    local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
    assert(text:find("$FORK_TAG", 1, true) and text:find("expanded", 1, true), text)
    jump("<CR>", "-- TODO: literal", 3)
    assert.equals(items[2].buf, api.nvim_get_current_buf())
  end)

  it(
    "opens a wiped quickfix target in a split, then reuses unsaved edits from a location list",
    function()
      local buf = vim.fn.bufadd(literal)
      vim.fn.setqflist({ { bufnr = buf, lnum = 2, col = 4, text = "marker" } })
      vim.cmd.normal(vim.g.mapleader .. "xq")
      local item = results("qflist", 1)[1]
      api.nvim_buf_delete(buf, { force = true })
      vim.cmd.tcd({ args = { root .. "/expanded" } })
      jump("<C-v>", "-- TODO: literal", 3)
      assert.equals(literal, api.nvim_buf_get_name(0))
      assert.equals(item.buf, api.nvim_get_current_buf())
      require("trouble").close("qflist")
      buf = api.nvim_get_current_buf()
      api.nvim_buf_set_lines(buf, 1, 2, false, { "-- edited" })
      vim.fn.setloclist(0, { { bufnr = buf, lnum = 2, col = 4, text = "unsaved" } })
      vim.cmd.normal(vim.g.mapleader .. "xL")
      assert.equals(literal, results("loclist", 1)[1].filename)
      jump("<C-s>", "-- edited", 3)
      assert.equals(buf, api.nvim_get_current_buf())
      assert.is_true(vim.bo.modified)
    end
  )

  it("keeps the current buffer separate from the workspace sibling", function()
    local ns = api.nvim_create_namespace("config.tests.trouble.paths")
    local buf, other = vim.fn.bufadd(literal), vim.fn.bufadd(expanded)
    api.nvim_win_set_buf(0, buf)
    vim.fn.bufload(other)
    for _, id in ipairs({ buf, other }) do
      vim.diagnostic.set(ns, id, { { lnum = 1, col = 3, message = "same" } })
    end
    vim.cmd.normal(vim.g.mapleader .. "xX")
    assert.equals(literal, results("diagnostics", 1)[1].filename)
    vim.cmd.normal("q")
    wait_for(function()
      return api.nvim_get_current_buf() == buf
    end)
    vim.cmd("Trouble workspace_diagnostics")
    local items = results("workspace_diagnostics", 2)
    assert.equals(literal, items[1].filename)
    assert.equals(expanded, items[2].filename)
    assert.is_not_equal(items[1].id, items[2].id)
    vim.diagnostic.reset(ns)
  end)

  local function transfer(entry)
    require("lazy").load({ plugins = { "telescope.nvim", "trouble.nvim" } })
    local picker = require("telescope.pickers").new(
      { initial_mode = "normal", previewer = false },
      {
        finder = require("telescope.finders").new_table({
          results = { entry },
          entry_maker = require("telescope.make_entry").gen_from_vimgrep({ cwd = root }),
        }),
        sorter = require("telescope.sorters").get_generic_fuzzy_sorter(),
      }
    )
    picker:find()
    local prompt = api.nvim_get_current_buf()
    wait_for(function()
      return picker.manager and picker.manager:num_results() == 1
    end)
    require("trouble.sources.telescope").open(prompt)
    return results("telescope", 1)[1].filename
  end

  it("refreshes the original Telescope results after a search in another tab", function()
    local owner = api.nvim_get_current_tabpage()
    assert.equals(literal, transfer("$FORK_TAG/marker.lua:2:4:literal"))
    local panel = api.nvim_get_current_win()
    vim.cmd.tabnew()
    assert.equals(expanded, transfer("expanded/marker.lua:2:4:expanded"))
    require("trouble").close("telescope")
    vim.cmd("tabclose!")
    assert.equals(owner, api.nvim_get_current_tabpage())
    assert.equals(panel, api.nvim_get_current_win())
    vim.cmd("Trouble telescope refresh")
    assert.equals(literal, results("telescope", 1)[1].filename)
    jump("<CR>", "-- TODO: literal", 3)
    assert.equals(literal, api.nvim_buf_get_name(0))
  end)

  if vim.fn.has("win32") == 0 then
    it("transfers an actual Telescope grep entry through a symlink parent", function()
      write("src/marker.lua", "-- lexical")
      local target = write("other/src/marker.lua", "-- physical")
      vim.fn.mkdir(root .. "/other/build", "p")
      assert(vim.uv.fs_symlink(root .. "/other/build", root .. "/alias"))
      assert.equals(target, transfer("alias/../src/marker.lua:2:4:physical"))
      jump("<CR>", "-- physical", 3)
      assert.equals(target, api.nvim_buf_get_name(0))
    end)
  end
end)
