-- A separate editor lets us opt into global directory handling before setup.
-- The normal config leaves it disabled. Use real files and both plugin APIs.
local root, host, backend = unpack(arg)
vim.env.AUTOSESSION_UNIT_TESTING, vim.env.NVIM = "1", nil
vim.opt.rtp:prepend(host)
vim.opt.rtp:prepend(backend)
local incoming = root .. "/incoming"
vim.fn.mkdir(incoming, "p")
vim.api.nvim_set_current_dir(incoming)
vim.o.sessionoptions = "buffers,curdir,tabpages"
local spec = dofile(host .. "/lua/plugins/session.lua")
local opts = spec.opts
opts.root_dir, opts.suppressed_dirs = root .. "/sessions/", {}
opts.auto_restore, opts.auto_save, opts.cwd_change_handling = true, true, true
local finished = false
opts.post_cwd_changed_cmds = {
  function()
    finished = true
  end,
}
spec.config(spec, opts)

local session = require("auto-session")
vim.cmd.edit(root .. "/B")
assert(session.save_session())
local path = vim.v.this_session
local saved = vim.fn.readfile(path, "b")
vim.cmd("noautocmd cd " .. vim.fn.fnameescape(root))
vim.v.this_session = ""
vim.cmd.edit(root .. "/A")

local host_writer, fork = require("config.session_script"), require("auto-session.atomic")
local publish, save = host_writer.publish, fork.save
local host_calls, fork_calls, posts = 0, 0, 0
host_writer.publish = function(...)
  host_calls = host_calls + 1
  return publish(...)
end
fork.save = function(...)
  fork_calls = fork_calls + 1
  return save(...)
end
vim.api.nvim_create_autocmd("SessionWritePost", {
  callback = function()
    posts = posts + 1
  end,
})
local function check(count)
  assert(
    host_calls == count and fork_calls == 0 and posts == count,
    vim.inspect({ host_calls, fork_calls, posts })
  )
end
assert(session.save_session())
check(1)
vim.cmd("AutoSession save")
check(2)
assert(session.auto_save_session())
check(3)

local draft = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(draft, 0, -1, false, { "unsaved" })
vim.cmd.cd(incoming)
assert(vim.wait(3000, function()
  return finished
end))
check(4)
assert(vim.api.nvim_get_current_buf() == draft and vim.bo[draft].modified)
assert(vim.api.nvim_buf_get_lines(draft, 0, -1, false)[1] == "unsaved")
assert(vim.fn.readfile(root .. "/A")[1] == "A")
assert(vim.v.this_session == "" and not require("auto-session.config").auto_save)
assert(not session.auto_save_session())
check(4)
assert(vim.deep_equal(saved, vim.fn.readfile(path, "b")))
