-- Diffview+ can install a closure that also advances its restore generation.
-- Guard the entire listener, without replacing it with a call to save().
local function save_review(callback, ev)
  local session = package.loaded["auto-session"]
  if session and ev.event == "SessionWritePost" then
    local managed = session.with_current_save(function()
      callback(ev)
    end)
    -- false is a lost generation or a failure. Only nil is a native write.
    if managed ~= nil then return end
  elseif session and vim.v.this_session ~= "" then
    -- Managed saves already emit SessionWritePost on exit. VimLeave has no
    -- generation to check and could recreate a deleted or superseded review.
    local root = vim.fn.fnamemodify(session.get_root_dir(), ":p")
    if vim.fs.dirname(vim.v.this_session) == vim.fs.normalize(root, { plain = true }) then
      return
    end
  end
  return callback(ev)
end

return function()
  local api = vim.api
  local group = "diffview_session"
  if vim.fn.exists("#" .. group) == 0 then return end
  local desc = "Guard Diffview session ownership"
  local events = { "VimLeave", "SessionWritePost" }
  for _, cmd in ipairs(api.nvim_get_autocmds({ group = group, event = events })) do
    local callback = cmd.callback
    if type(callback) == "function" and cmd.desc ~= desc then
      api.nvim_del_autocmd(cmd.id)
      api.nvim_create_autocmd(cmd.event, {
        group = group,
        desc = desc,
        pattern = cmd.pattern,
        once = cmd.once,
        callback = function(ev)
          return save_review(callback, ev)
        end,
      })
    end
  end
end
