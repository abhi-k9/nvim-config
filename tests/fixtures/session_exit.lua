-- Let the parent inspect the actual files both before and after VimLeavePre.
-- A second editor can publish while this one still owns the older version.
local barrier = dofile("tests/fixtures/barrier.lua")
local root, host, backend, mode = unpack(arg)
vim.env.AUTOSESSION_UNIT_TESTING, vim.env.NVIM = "1", nil
vim.opt.rtp:prepend(host)
vim.opt.rtp:prepend(backend)
vim.api.nvim_set_current_dir(root)
vim.o.swapfile = false
vim.o.sessionoptions = "buffers,curdir,tabpages"
local session = require("auto-session")
local opts = dofile(host .. "/lua/plugins/session.lua").opts
opts.root_dir, opts.suppressed_dirs = root .. "/sessions/", {}
opts.auto_save, opts.auto_restore = true, false
session.setup(opts)

if mode == "stale" then
  assert(session.restore_session("Example"))
else
  if mode == "cd" then
    vim.fn.mkdir("other")
    vim.cmd.cd("other")
    vim.cmd.edit("../B")
    assert(session.save_session())
    vim.cmd.cd("..")
  end
  vim.cmd.edit("A")
  assert(session.save_session())
  assert(vim.fn.writefile({ "review" }, vim.v.this_session .. ".diffview.json") == 0)
end
local active = vim.v.this_session
if mode == "cd" then vim.cmd.cd("other") end
vim.cmd("silent %bwipeout!")
assert(active == vim.v.this_session and require("auto-session.lib").only_blank_buffers_left())

local events = {}
local function record(event)
  events[#events + 1] = event
end
require("config.settings").configure({
  sessions = {
    suppress = function(ctx)
      record(ctx.session_name or "directory")
      return mode == "suppressed"
    end,
  },
})
local config = require("auto-session.config")
for _, hook in ipairs({ "pre_save_cmds", "save_complete_cmds", "pre_delete_cmds" }) do
  config[hook] = vim.list_extend(vim.list_slice(config[hook] or {}), {
    function()
      record(hook)
    end,
  })
end
vim.api.nvim_create_autocmd("VimLeave", {
  callback = function()
    assert(vim.fn.writefile(events, root .. "/events") == 0)
  end,
})
barrier.publish(root .. "/ready", vim.fs.basename(active))
assert(vim.wait(15000, function()
  return vim.fn.filereadable(root .. "/go") == 1
end))
vim.cmd("qall!")
