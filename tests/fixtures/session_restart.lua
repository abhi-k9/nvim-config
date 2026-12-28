-- Both sides of a real :restart! use this init. Neither process receives
-- the other's Lua state. Restore only when the handoff is safe.
local mode = vim.env.RESTART_MODE
local review = mode == "review" or mode == "named"
local skip = mode == "timeout" or mode == "draft"
local restarted = vim.v.startreason == "restart!"
local root = vim.fn.getcwd() .. "/.git/"
vim.env.AUTOSESSION_UNIT_TESTING, vim.env.NVIM = "1", nil
local tests = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
local barrier = dofile(tests .. "/fixtures/barrier.lua")
dofile(tests .. "/minimal_init.lua")
local config = require("auto-session.config")
config.root_dir, config.suppressed_dirs = root .. "sessions/", {}
config.auto_save, config.auto_restore = not restarted or skip, true
assert(config.restart_wait_ms == 5000)

-- A scheduled callback can run before the outgoing editor has exited.
-- Observe the public startup hooks without replacing the config's restore work.
local restored, skipped, blocked
local scope_loads = 0
if restarted then
  -- AutoSession owns the restore. Scope must be ready before VimEnter
  -- and must not also apply the map on each buffer's SessionLoadPost.
  local scope = assert(package.loaded["scope.session"], "Scope missing at startup")
  local deserialize = scope.deserialize_state
  scope.deserialize_state = function(...)
    scope_loads = scope_loads + 1
    return deserialize(...)
  end
  table.insert(config.post_restore_cmds, function()
    restored = true
  end)
  config.no_restore_cmds = {
    function(startup)
      skipped = startup
    end,
  }
end

if restarted and skip then
  -- Shorten the parent-exit wait only for the timeout case.
  if mode == "timeout" then config.restart_wait_ms = 25 end
  config.auto_delete_empty_sessions = false
  -- Run after AutoSession.start, while automatic saving should be blocked.
  vim.api.nvim_create_autocmd("VimEnter", {
    once = true,
    callback = function()
      if mode == "draft" then vim.api.nvim_buf_set_lines(0, 0, -1, false, { "draft text" }) end
      blocked = require("auto-session").auto_save_session() == false
    end,
  })
end

local session = require("auto-session")
local name = "review %20 notes"
local counting = restarted
local atomic = require("auto-session.atomic")
local save = atomic.save
atomic.save = function(...)
  if counting then vim.fn.writefile({ "writer" }, root .. "events", "a") end
  return save(...)
end

local function ready()
  local lib = package.loaded["diffview.lib"]
  return lib and lib.get_current_view() and vim.t.git_review
end

local function run()
  if restarted then
    -- AutoSession has now captured the outgoing editor as its parent.
    -- In the timeout case keep that editor alive until the decision.
    local parent = vim.uv.os_getppid()
    local function release_parent()
      barrier.publish(root .. "replacement-pid", tostring(vim.fn.getpid()))
    end
    if mode ~= "timeout" then release_parent() end
    assert(
      vim.wait(7000, function()
        return restored or skipped
      end),
      "no startup decision"
    )
    if mode == "timeout" then
      release_parent()
      assert(
        vim.wait(5000, function()
          return vim.uv.os_getppid() ~= parent
        end),
        "replacement was not adopted"
      )
    end
  end
  if restarted and skip then
    assert(scope_loads == 0, "restored tab groups after a skipped restart")
    assert(blocked and skipped and not config.auto_save, "unprotected restart")
    assert(vim.v.this_session == "" and #vim.api.nvim_list_tabpages() == 1)
    if mode == "draft" then
      assert(vim.bo.modified and vim.api.nvim_get_current_line() == "draft text")
    end
    return
  end
  if restarted then
    assert(restored and #vim.api.nvim_list_tabpages() == 2, "missing second tab")
    assert(scope_loads == 1, "expected one tab group restore, got " .. scope_loads)
    if mode == "named" then
      assert(session.manually_named_session, "lost manual identity")
      assert(vim.fn.fnamemodify(vim.v.this_session, ":t") == "review%20%2520%20notes.vim")
      assert(vim.fn.filereadable(vim.v.this_session .. ".diffview.json") == 1)
    end
    if review then
      assert(vim.wait(4000, ready), "review did not reopen")
      require("config.git_review").close()
      assert(vim.fn.expand("%:t") == "b.txt", "lost source")
    else
      assert(not package.loaded["diffview.session"], "loaded Diffview")
      assert(vim.fn.expand("%:t") == "a.txt", "lost active tab")
      vim.cmd.tabprevious()
      assert(vim.fn.expand("%:t") == "b.txt", "lost first tab")
    end
    return
  end
  -- Seed competing layouts after startup and before counting writes.
  if mode == "named" then
    vim.cmd.edit("a.txt")
    assert(session.save_session())
    assert(session.save_session(name))
  end
  counting = true
  vim.cmd.edit("b.txt")
  if review then
    vim.cmd.DiffviewOpen()
    assert(vim.wait(4000, ready), "review did not open")
  else
    vim.cmd.tabedit("a.txt")
    require("lazy").load({ plugins = { "nvim-dap-ui" } })
    local ui = require("dapui")
    ui.open({ layout = 1 })
    assert(vim.fn.bufwinid(ui.elements.scopes.buffer()) > 0)
    local suspend = ui.suspend
    ui.suspend = function()
      local resume = suspend()
      return function()
        vim.fn.writefile({ "reopened DAP during shutdown" }, root .. "events", "a")
        resume()
      end
    end
  end
  vim.api.nvim_create_autocmd({ "SessionWritePre", "SessionWritePost" }, {
    callback = function(ev)
      vim.fn.writefile({ ev.event }, root .. "events", "a")
      if ev.event == "SessionWritePre" then
        -- ZR saves synchronously before launching the replacement. Hold
        -- publication across a real event-loop turn, then check that order.
        dofile(tests .. "/fixtures/drain.lua")(300)
        assert(not vim.uv.fs_stat(root .. "replacement-pid"))
      end
    end,
  })
  -- If we exit before the replacement loads AutoSession, it could mistake
  -- the supervisor for the outgoing editor and wait on the wrong process.
  vim.api.nvim_create_autocmd("VimLeavePre", {
    once = true,
    callback = function()
      assert(
        vim.wait(5000, function()
          return vim.fn.filereadable(root .. "replacement-pid") == 1
        end),
        "replacement did not start"
      )
    end,
  })
  vim.api.nvim_feedkeys("ZR", "mx", false)
end

vim.api.nvim_create_autocmd("VimEnter", {
  once = true,
  callback = vim.schedule_wrap(function()
    local ok, err = xpcall(run, debug.traceback)
    if restarted or not ok then
      local published, failure =
        pcall(barrier.publish, root .. "restarted", ok and "passed" or tostring(err))
      if not published then
        io.stderr:write(tostring(failure) .. "\n")
        vim.cmd("cquit 1")
      end
      vim.cmd("qa!")
    end
  end),
})
