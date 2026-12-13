-- Native filesystem coverage with the configured Scope fork.
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(assert(arg[1], "pass the Scope checkout path"))
local scope = require("scope")
scope.setup()
local function normal(path)
  return vim.fs.normalize(path, { plain = true })
end
local root = normal(vim.fn.tempname() .. " session $NVIM_SCOPE_LITERAL % #")
vim.fn.mkdir(root, "p")
vim.env.NVIM_SCOPE_LITERAL = "must-not-expand"

local ok, err = xpcall(function()
  local names = {
    root .. "/hidden 東京 $NVIM_SCOPE_LITERAL # % [x].txt",
    root .. "/other tab with spaces.txt",
  }
  if vim.fn.has("win32") == 0 then
    names[3] = root .. "/hidden | let g:session_filename_executed = 1"
  end
  for _, name in ipairs(names) do
    assert(vim.fn.writefile({ name }, name) == 0)
  end

  -- Scope must reuse the existing buffer and create the others by literal name.
  local existing = vim.fn.bufadd(names[1])
  vim.cmd("tabnew")
  local tabs = vim.api.nvim_list_tabpages()
  local current = vim.api.nvim_get_current_tabpage()
  local first = { names[1], names[1] }
  if names[3] then first[#first + 1] = names[3] end
  vim.g.ScopeState = vim.json.encode({ cache = { first, { names[2] } }, last_tab = 99999 })
  local policy = require("config.session")
  assert(policy.restore_scopes())
  assert(scope.buffers(tabs[1])[1] == existing, "existing buffer not reused")
  assert(#scope.buffers(tabs[1]) == (names[3] and 2 or 1), "duplicate buffer not coalesced")
  assert(vim.g.session_filename_executed == nil, "filename executed as Ex code")
  for tab, buffers in pairs(scope.snapshot()) do
    for _, buf in ipairs(buffers) do
      local name = normal(vim.api.nvim_buf_get_name(buf))
      assert(vim.tbl_contains(names, name), "filename expanded: " .. name)
      assert(vim.bo[buf].buflisted == (tab == current), "wrong tab visibility")
      vim.fn.bufload(buf)
      assert(vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == name, "wrong file loaded")
    end
  end
  assert(#scope.buffers(current) == 1, "a background read changed the active tab")
  policy.save_scopes()
  local saved = vim.json.decode(vim.g.ScopeState)
  assert(normal(saved.cache[1][1]) == names[1] and normal(saved.cache[2][1]) == names[2])
  assert(saved.last_tab == 0, "session unexpectedly contains a tab handle")
  package.loaded.scope = nil
  policy.save_scopes()
  assert(vim.g.ScopeState == nil, "stale metadata retained without scope.nvim")
end, debug.traceback)
vim.cmd("silent! tabonly!")
vim.cmd("silent! %bwipeout!")
vim.fn.delete(root, "rf")
assert(ok, err)
print("session scope fixture passed")
