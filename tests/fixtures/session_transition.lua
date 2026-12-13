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
local session = require("auto-session")
session.setup(opts)
vim.cmd.edit(root .. "/B")
assert(session.save_session())
local path = vim.v.this_session
local saved = vim.fn.readfile(path, "b")
vim.cmd("noautocmd cd " .. vim.fn.fnameescape(root))
vim.v.this_session = ""
vim.cmd.edit(root .. "/A")

assert(#vim.api.nvim_get_runtime_file("lua/config/session_script.lua", true) == 0)
local results = {}
table.insert(require("auto-session.config").save_complete_cmds, function(result)
  results[#results + 1] = result
end)
local fork = require("auto-session.atomic")
local save = fork.save
local fork_calls, posts = 0, 0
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
  assert(fork_calls == count and posts == count, vim.inspect({ fork_calls, posts }))
  -- The first attempt is vetoed. Filtered requests do not dispatch completion.
  assert(#results == count + 1, vim.inspect(results))
  local result = results[#results]
  assert(result.success == (count > 0) and result.published == result.success)
  assert(result.reason == (result.success and "success" or "veto"))
  assert(result.is_autosave == (count == 0 or count >= 4))
end
-- An automatic veto must precede the writer, even when a manual save is allowed.
local settings = require("config.settings")
local vetoes = 0
settings.configure({
  sessions = {
    suppress = function(ctx)
      if ctx.session_name == nil then vetoes = vetoes + 1 end
      return true
    end,
  },
})
assert(not session.auto_save_session())
assert(vetoes == 1)
check(0)
assert(session.save_session())
assert(vetoes == 1)
settings.reset()
check(1)
vim.cmd("AutoSession save")
check(2)
for _, binding in ipairs(spec.keys) do
  if binding[1] == "<leader>wS" then
    vim.keymap.set("n", binding[1], binding[2])
    vim.api.nvim_feedkeys(vim.keycode("<leader>wS"), "mx", false)
  end
end
check(3)
assert(session.auto_save_session())
check(4)

local draft = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(draft, 0, -1, false, { "unsaved" })
vim.cmd.cd(incoming)
assert(vim.wait(3000, function()
  return finished
end))
check(5)
assert(vim.api.nvim_get_current_buf() == draft and vim.bo[draft].modified)
assert(vim.api.nvim_buf_get_lines(draft, 0, -1, false)[1] == "unsaved")
assert(vim.fn.readfile(root .. "/A")[1] == "A")
assert(vim.v.this_session == "" and not require("auto-session.config").auto_save)
assert(not session.auto_save_session())
check(5)
assert(vim.deep_equal(saved, vim.fn.readfile(path, "b")))
