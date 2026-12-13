-- Loaded on demand. Use Diffview's public entry points and lifecycle hooks.
local M = {}
local api = vim.api

local function origin(win)
  return { win = win, buf = api.nvim_win_get_buf(win) }
end

-- Tab-local state dies with its view, including on :tabclose. Keep handles,
-- not tab numbers (tabs move) or a global "last window" (reviews can nest).
function M.opened(view)
  local tab = api.nvim_list_tabpages()[vim.fn.tabpagenr("#")]
  local adapter = view.adapter
  vim.t[view.tabpage].git_review = {
    origin = tab and tab ~= view.tabpage and origin(api.nvim_tabpage_get_win(tab)) or nil,
    root = adapter and adapter.config_key == "git" and adapter.ctx.toplevel or nil,
  }
end

function M.close()
  local review = vim.t.git_review
  if not review then return end
  local tab, from = api.nvim_get_current_tabpage(), review.origin
  -- Let the plugin veto closing modified index buffers. Never force-close
  -- or replace a buffer in a window the user has since repurposed.
  if
    not require("diffview").close(nil, { force = false })
    or api.nvim_tabpage_is_valid(tab)
    or not from
  then
    return
  end
  if api.nvim_win_is_valid(from.win) and api.nvim_win_get_buf(from.win) == from.buf then
    api.nvim_set_current_win(from.win)
  end
end

local function open(args)
  local tab = api.nvim_get_current_tabpage()
  local from = origin(api.nvim_get_current_win())
  require("diffview").open(args)
  -- An identical comparison can reuse an existing tab without view_opened.
  local review = vim.t.git_review
  if review and tab ~= api.nvim_get_current_tabpage() then
    review.origin = from
    vim.t.git_review = review
  end
end

function M.toggle()
  if vim.t.git_review then return M.close() end
  open({})
end

return M
