-- Run twice from git_review_spec.lua. Loading Diffview in the writer must
-- not hide a missing lazy trigger in the reader.
local repo, phase = unpack(arg)
vim.go.loadplugins = true
dofile("tests/minimal_init.lua")
vim.api.nvim_set_current_dir(repo)
local session = require("auto-session")
require("auto-session.config").root_dir = repo .. "/.git/sessions/"
assert(not package.loaded["diffview.lib"])

local function review_ready()
  local lib = package.loaded["diffview.lib"]
  local view = lib and lib.get_current_view()
  if not view or not vim.t.git_review then return false end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.api.nvim_buf_get_name(buf):match("/:0:/a.txt$") then
      return vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "base"
    end
  end
  return false
end

if phase == "save" then
  vim.cmd.edit("b.txt")
  vim.cmd.DiffviewOpen()
  assert(vim.wait(4000, review_ready), "review never opened")
  assert(session.save_session("Review"))
  assert(vim.fn.filereadable(vim.v.this_session .. ".diffview.json") == 1)
else
  assert(session.restore_session("Review"))
  assert(vim.wait(4000, review_ready), "inert review after restore")
  assert(#vim.api.nvim_list_tabpages() == 2, "orphaned review tab")
  require("config.git_review").close()
  assert(vim.fn.expand("%:t") == "b.txt", "lost the source file")
end
