-- The portable runner has an attached UI. Exercise the actual / mapping,
-- NUI input callbacks, replacement search and final selection together.
local api = vim.api
local root = vim.fn.tempname()
vim.fn.mkdir(root, "p")
root = assert(vim.uv.fs_realpath(root))
for _, name in ipairs({ "apple.txt", "almond.txt", "kiwi.txt" }) do
  assert(vim.fn.writefile({}, root .. "/" .. name) == 0)
end

local function exercise()
  vim.cmd.tcd(vim.fn.fnameescape(root))
  local editor = api.nvim_get_current_win()
  require("neo-tree.command").execute({ action = "focus", source = "filesystem", dir = root })
  local state = require("neo-tree.sources.manager").get_state("filesystem")
  local function visible(name)
    local lines = api.nvim_buf_get_lines(state.bufnr, 0, -1, false)
    return table.concat(lines, "\n"):find(name, 1, true) ~= nil
  end
  assert(
    vim.wait(5000, function()
      return visible("kiwi.txt")
    end, 10),
    "missing tree rows"
  )
  vim.cmd.normal("/")
  assert(vim.wait(2000, function()
    return vim.bo.filetype == "neo-tree-popup"
  end, 10))
  local prompt = api.nvim_get_current_buf()
  local function type_query(value)
    api.nvim_buf_set_lines(prompt, 0, -1, false, { " " .. value })
  end
  -- A directory refresh can also draw the fixture files. Wait for the
  -- requested filter and its separate selection callback before editing.
  local function check_query(query, expected)
    type_query(query)
    local selected
    local matched = vim.wait(5000, function()
      local row = api.nvim_win_get_cursor(state.winid)[1]
      local node = state.tree:get_node(row)
      selected = node and node.name
      local top = state.tree:get_nodes()[1]
      return top
        and top.search_pattern == query
        and selected == expected
        and visible("apple.txt")
        and visible("almond.txt") == (query == "a")
        and not visible("kiwi.txt")
    end, 10)
    if not matched then
      error("Unexpected results for " .. query .. " " .. vim.inspect({
        selected = selected,
        pattern = state.search_pattern,
        root = state.path,
        rows = api.nvim_buf_get_lines(state.bufnr, 0, -1, false),
      }))
    end
  end
  check_query("a", "almond.txt")
  check_query("ap", "apple.txt")
  assert(api.nvim_get_current_buf() == prompt, "search took focus from the prompt")
  type_query("")
  assert(
    vim.wait(5000, function()
      return visible("kiwi.txt")
    end, 10),
    "clear left stale results"
  )
  api.nvim_set_current_win(editor)
  assert(vim.wait(2000, function()
    return not api.nvim_buf_is_valid(prompt)
  end, 10))
  assert(api.nvim_get_current_win() == editor, "closing the prompt moved focus")
end

vim.cmd.tabnew()
local ok, err = xpcall(exercise, debug.traceback)
vim.cmd("tabclose!")
vim.fn.delete(root, "rf")
assert(ok, tostring(err))
