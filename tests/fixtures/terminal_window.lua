-- Start with a live background shell. A split copies its buffer without
-- necessarily delivering another BufEnter when the original is repurposed.
return function(shell)
  local api = vim.api
  local editor, job, buf = api.nvim_get_current_win(), shell.job_id, shell.bufnr
  vim.cmd(shell.id .. "TermFocus")
  local tracked = shell.window
  vim.cmd.split()
  local survivor = api.nvim_get_current_win()
  local draft = api.nvim_create_buf(true, false)
  api.nvim_win_set_buf(tracked, draft)
  api.nvim_buf_set_lines(draft, 0, -1, false, { "unsaved editor text" })
  local count = #api.nvim_list_wins()

  vim.cmd(shell.id .. "TermFocus")
  assert(#api.nvim_list_wins() == count, "TermFocus duplicated a visible shell")
  assert(api.nvim_get_current_win() == survivor and shell:is_focused())
  assert(vim.deep_equal(vim.fn.win_findbuf(buf), { survivor }))
  vim.cmd(shell.id .. "TermHide")
  assert(not shell:is_open() and api.nvim_get_current_win() == editor)
  assert(shell.job_id == job and shell.bufnr == buf and vim.fn.jobwait({ job }, 0)[1] == -1)
  assert(api.nvim_win_get_buf(tracked) == draft and vim.bo[draft].modified)
  assert(api.nvim_buf_get_lines(draft, 0, 1, false)[1] == "unsaved editor text")
  api.nvim_win_close(tracked, true)
  api.nvim_buf_delete(draft, { force = true })
end
