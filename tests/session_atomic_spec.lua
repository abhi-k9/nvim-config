-- Run writers outside the spec editor so termination really interrupts a save.
-- Keep every path, even the session root, local to this test.
local barrier = dofile("tests/fixtures/barrier.lua")
describe("session replacement", function()
  local dir, child, job
  local script = [=[
    local barrier = dofile("tests/fixtures/barrier.lua")
    local root, host, backend, operation = unpack(arg)
    vim.opt.rtp:prepend(host)
    vim.opt.rtp:prepend(backend)
    vim.api.nvim_set_current_dir(root)
    vim.o.swapfile = false
    vim.o.sessionoptions = "buffers,curdir,tabpages"
    local session = require("auto-session")
    local posts, events = {}, {}
    local spec = dofile(host .. "/lua/plugins/session.lua")
    session.setup(vim.tbl_extend("force", spec.opts, {
      root_dir = operation == "relative-root" and "sessions/" or root .. "/sessions/",
      auto_save = false,
      auto_restore = false,
      save_extra_cmds = {function() return "let g:SavedBy = '" .. operation .. "'" end},
      post_save_cmds = {function(name)
        table.insert(posts,{name, vim.v.this_session})
      end},
    }))
    local name = "Example"
    local path = session.get_root_dir() .. name .. ".vim"
    local function layout()
      local names = {}
      for _,tab in ipairs(vim.api.nvim_list_tabpages()) do
        local win = vim.api.nvim_tabpage_get_win(tab)
        local file = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win))
        names[#names + 1] = vim.fs.basename(file)
      end
      return table.concat(names, "|")
    end
    if operation == "validate" then
      local check = root .. "/sessions/Large.vim"
      local read, requests = vim.uv.fs_read, {}
      vim.uv.fs_read = function(fd, bytes, offset)
        requests[#requests + 1] = {bytes, offset}
        return read(fd, bytes, offset)
      end
      -- The fork must validate before any pre-restore hook. Stop there to
      -- measure validation alone, without sourcing a 256 KiB Vim comment.
      local reached = 0
      require("auto-session.config").pre_restore_cmds = {function()
        reached = reached + 1
        return false
      end}
      local function check_file()
        assert(session.restore_session_file(check, {is_autorestore=true}) == false)
      end
      check_file()
      vim.uv.fs_read = read
      assert(reached == 1)
      assert(vim.deep_equal(requests, {{64,0}, {1024,vim.fn.getfsize(check)-1024}}),vim.inspect(requests))
      vim.fn.writefile({"let g:CustomSession = 1"}, check)
      check_file()
      assert(reached == 2)
      local header = "let SessionLoad = 1"
      for n=1,#header do
        vim.fn.writefile({header:sub(1,n)},check,"b")
        check_file()
        assert(reached == 2, "accepted header prefix " .. n)
      end
      return
    end
    if operation == "alternate" then
      local config = require("auto-session.config")
      config.pre_restore_cmds = { function() return false end }
      assert(session.save_session("weekly notes"))
      local active = vim.v.this_session
      assert(session.manually_named_session)
      assert(session.autosave_and_restore(name, { is_autorestore = true }) == false)
      assert(vim.v.this_session == active and session.manually_named_session)
      return
    end
    if operation == "no-pre-event" then
      -- Simulate the event set of Neovim 0.12.0 on the host CI runtime.
      local exists, exec = vim.fn.exists, vim.api.nvim_exec_autocmds
      vim.fn.exists = function(query)
        if query == "##SessionWritePre" then return 0 end
        return exists(query)
      end
      vim.api.nvim_exec_autocmds = function(event, opts)
        assert(event ~= "SessionWritePre", "unsupported SessionWritePre")
        return exec(event, opts)
      end
    end
    if operation == "relative-root" then
      assert(session.save_session("weekly notes"))
      assert(vim.v.this_session == vim.fn.fnamemodify("sessions/weekly%20notes.vim", ":p"))
      assert(session.delete_session("weekly notes"))
      assert(vim.v.this_session == "" and not session.manually_named_session)
      return
    end
    if operation == "named-data" then
      local config = require("auto-session.config")
      local payload = "first line\nsecond line\n'quoted' \\ end"
      local received, restored
      config.save_extra_cmds = {function(logical)
        received = logical
        return {"let g:LineOne = 1\nlet g:LineTwo = 2"}
      end}
      config.save_extra_data = function(logical) assert(logical == "weekly notes"); return payload end
      config.restore_extra_data = function(logical, data) restored = {logical, data} end
      vim.cmd.edit("A")
      vim.cmd("AutoSession save weekly notes")
      assert(received == "weekly notes", vim.inspect(received))
      vim.cmd.edit("B")
      vim.cmd("AutoSession restore weekly notes")
      assert(vim.fn.expand("%:t") == "A")
      assert(vim.g.LineOne == 1 and vim.g.LineTwo == 2)
      assert(vim.deep_equal(restored, {"weekly notes",payload}), vim.inspect(restored))
      return
    end
    if operation == "restore" then
      assert(session.restore_session(name))
      vim.fn.writefile({layout(),vim.g.SavedBy},"result")
      return
    end
    if operation == "replace-restore" then
      vim.cmd.edit("C")
      vim.cmd.tabedit("D")
      local windows = vim.api.nvim_list_wins()
      local config = require("auto-session.config")
      table.insert(config.pre_restore_cmds, function()
        assert(vim.fn.rename(path, path .. ".old") == 0)
        vim.fn.writefile({"let g:ReplacementRan = 1"}, path)
      end)
      assert(not session.restore_session(name))
      assert(vim.fn.filereadable(path .. ".old") == 1 and not vim.g.ReplacementRan)
      assert(layout() == "C|D" and vim.deep_equal(windows, vim.api.nvim_list_wins()))
      return
    end
    if operation == "empty" or operation == "truncated" then
      vim.cmd.edit("A")
      vim.cmd.tabedit("B")
      assert(not session.restore_session(name))
      assert(layout() == "A|B")
      return
    end
    local function pause()
      barrier.publish("ready", "ready")
      assert(vim.wait(20000, function() return vim.fn.filereadable("go") == 1 end))
    end
    if operation == "slow-delete" then
      require("auto-session.config").pre_delete_cmds = { pause }
      assert(session.delete_session(name) == false, "deleted a replacement layout")
      return
    end
    if operation == "delete" then
      vim.cmd("AutoSession delete " .. name)
      return
    end
    if operation == "collision" then
      vim.cmd.edit("C")
      assert(not session.save_session(name .. "x"))
      assert(not session.save_session(name))
      assert(not session.restore_session(name))
      assert(layout() == "C" and #posts == 0 and #events == 0)
      return
    end
    if operation == "suffix" then
      assert(not session.save_session(name .. "x"))
      return
    end
    if operation == "args" or operation == "fail" then
      vim.cmd("args A B C")
      vim.cmd("next")
      local original = vim.fn.argv()
      local index = vim.fn.argidx()
      if operation == "args" then
        vim.cmd("AutoSession save " .. name)
        assert(vim.deep_equal(original,vim.fn.argv()) and vim.fn.argidx() == index)
        vim.cmd("arglocal D A")
        local id = vim.fn.arglistid()
        assert(session.save_session(name))
        assert(vim.fn.arglistid() == id and vim.deep_equal({"D","A"},vim.fn.argv()))
        vim.cmd("argglobal")
        assert(vim.deep_equal(original,vim.fn.argv()))
        return
      end
    end
    if operation == "first" then
      vim.cmd.edit("A")
      vim.cmd.tabedit("B")
    else
      vim.cmd.edit(operation == "slow" and "D" or "C")
    end
    local initial = vim.v.this_session
    vim.api.nvim_create_autocmd("SessionWritePost",{callback=function()
      events[#events+1] = vim.v.this_session
    end})
    if operation == "slow" or operation == "command" or operation == "mapping" then
      vim.api.nvim_create_autocmd("SessionWritePre",{once=true,callback=pause})
    elseif operation == "partial" then
      local command = vim.cmd
      vim.cmd = function(cmd)
        local result = command(cmd)
        if cmd:find("mksession!", 1, true) then
          vim.fn.writefile({"let SessionLoad = 1"},vim.v.this_session)
        end
        return result
      end
    elseif operation == "readonly" then
      vim.api.nvim_create_autocmd("SessionWritePre",{once=true,callback=function()
        assert(vim.fn.rename(path, path .. ".old") == 0)
        vim.fn.writefile({"replacement"}, path)
        assert(vim.fn.setfperm(path,"r--r--r--") == 1)
      end})
    elseif operation == "fail" then
      local rename = vim.uv.fs_rename
      vim.uv.fs_rename = function(from,to)
        if to == path then return nil, "injected rename failure" end
        return rename(from,to)
      end
    end
    if operation == "command" then
      vim.cmd("AutoSession save " .. name)
      return
    elseif operation == "mapping" then
      vim.v.this_session = path
      session.manually_named_session = true
      for _, binding in ipairs(spec.keys) do
        if binding[1] == "<leader>wS" then
          vim.keymap.set("n",binding[1],binding[2])
          vim.api.nvim_feedkeys(vim.keycode("<leader>wS"), "mx", false)
          return
        end
      end
      error("missing session mapping")
    end
    local nested
    if operation == "extra-error" then
      require("auto-session.config").save_extra_cmds = {function() error("could not collect extra commands") end}
    elseif operation == "shada-error" then
      require("auto-session.config").save_and_restore_shada = true
      local cmd = vim.cmd
      vim.cmd = function(s)
        if s:match("^wshada!") then error("injected ShaDa failure") end
        return cmd(s)
      end
    elseif operation == "reenter" then
      vim.api.nvim_create_autocmd("SessionWritePre", {once=true,callback=function()
        nested = session.save_session("Nested")
      end})
    elseif operation == "symlink" then
      assert(session.save_session(name) == false and vim.v.this_session == initial)
      assert(#posts == 0 and #events == 0)
      return
    end
    if operation == "stop-extra" or operation == "fail-extra" or operation == "delay-extra" then
      local write = vim.fn.writefile
      vim.fn.writefile = function(lines, file, ...)
        if lines[1] and lines[1]:match("^let g:SavedBy") then
          -- A partial write to the live file would leave executable Vimscript.
          assert(write({"let g:SavedBy = '"}, file, "b") == 0)
          if operation == "fail-extra" then return -1 end
          pause()
        end
        return write(lines, file, ...)
      end
    end
    local saved = session.save_session(name)
    if operation == "reenter" then
      assert(nested == false and not vim.uv.fs_stat(session.get_root_dir() .. "Nested.vim"))
    end
    if operation == "fail-extra" or operation == "readonly-extra" or operation == "delay-extra"
        or operation == "extra-error" or operation == "shada-error" then
      assert(saved == false and #events == 1 and #posts == 0 and vim.v.this_session == path)
      return
    end
    if operation == "fail" then assert(vim.deep_equal({"A","B","C"}, vim.fn.argv())) end
    if operation == "fail" or operation == "partial" or operation == "readonly" then
      assert(saved == false and vim.v.this_session == initial)
      assert(#posts == 0 and #events == 0)
    else
      assert(saved and vim.v.this_session == path)
      assert(vim.deep_equal(posts,{{name,path}}))
      assert(vim.deep_equal(events,{path}))
    end
  ]=]

  local function spawn(action, fixture)
    return vim.system({
      vim.v.progpath,
      "--headless",
      "--noplugin",
      "-i",
      "NONE",
      "-u",
      "NONE",
      "-l",
      fixture or child,
      dir,
      vim.fn.stdpath("config"),
      require("lazy.core.config").plugins["auto-session"].dir,
      action,
    }, { text = true })
  end

  local function finish(process)
    local result = process:wait(15000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, (result.stdout or "") .. (result.stderr or ""))
  end

  local function restored(files, writer)
    finish(spawn("restore"))
    assert.same({ files, writer }, vim.fn.readfile(dir .. "/result"))
  end

  before_each(function()
    dir = vim.fn.tempname() .. " space"
    vim.fn.mkdir(dir, "p")
    child = dir .. "/writer.lua"
    vim.fn.writefile(vim.split(script, "\n"), child)
    for _, name in ipairs({ "A", "B", "C", "D" }) do
      vim.fn.writefile({ name }, dir .. "/" .. name)
    end
    finish(spawn("first"))
  end)

  after_each(function()
    if job then
      if not job:is_closing() then job:kill(9) end
      job:wait(5000)
    end
    job = nil
    vim.fn.delete(dir, "rf")
  end)

  local function interrupt_writer()
    job:kill(9)
    local result = job:wait(5000)
    job = nil
    -- libuv on Windows can report termination as an exit code.
    assert.is_true(
      result.signal == 9 or (vim.fn.has("win32") == 1 and result.code ~= 0 and result.code ~= 124),
      vim.inspect(result)
    )
  end

  local function pause_writer(action, fixture)
    job = spawn(action or "slow", fixture)
    local payload = barrier.await(job, dir .. "/ready", 10000)
    if fixture then
      assert.equals(payload, vim.fs.basename(payload))
      assert.equals(1, vim.fn.filereadable(dir .. "/sessions/" .. payload))
    else
      assert.equals("ready", payload)
    end
    return payload
  end

  for mode, description in pairs({
    suppressed = "keeps a suppressed layout on empty exit without starting save or delete hooks",
    cd = "keeps both directory layouts after changing cwd before empty exit",
    stale = "keeps a newer editor's publication on empty exit",
    owned = "deletes only the unchanged owned layout and review on empty exit",
  }) do
    it(description, function()
      local active = pause_writer(mode, "tests/fixtures/session_exit.lua")
      if mode == "stale" then finish(spawn("replace")) end
      local function snapshot()
        local files = {}
        for _, name in ipairs(vim.fn.readdir(dir .. "/sessions")) do
          files[name] = vim.fn.readfile(dir .. "/sessions/" .. name, "b")
        end
        return files
      end
      local expected = snapshot()
      local events = { mode == "stale" and "Example" or "directory" }
      if mode == "owned" then
        assert.is_table(expected[active])
        assert.is_table(expected[active .. ".diffview.json"])
        expected[active], expected[active .. ".diffview.json"] = nil, nil
        events[#events + 1] = "pre_delete_cmds"
      end
      barrier.publish(dir .. "/go", "go")
      finish(job)
      job = nil
      assert.same(expected, snapshot())
      assert.same(events, vim.fn.readfile(dir .. "/events"))
      if mode == "stale" then restored("C", "replace") end
    end)
  end

  it("restores both original tabs after killing an overwrite, then replaces them", function()
    pause_writer()
    interrupt_writer()
    restored("A|B", "first")
    finish(spawn("replace"))
    restored("C", "replace")
  end)

  for _, action in ipairs({ "command", "mapping" }) do
    it("survives an interrupted save through the " .. action, function()
      pause_writer(action)
      interrupt_writer()
      restored("A|B", "first")
    end)
  end

  it("keeps the script and companion and suppresses success hooks on a failed rename", function()
    finish(spawn("fail"))
    restored("A|B", "first")
    assert.same({ "Example.vim", "Examplex.vim" }, vim.fn.readdir(dir .. "/sessions"))
  end)

  it("preserves complete extra commands when their writer is interrupted", function()
    local extra = dir .. "/sessions/Examplex.vim"
    local original = vim.fn.readfile(extra, "b")
    pause_writer("stop-extra")
    interrupt_writer()
    assert.same(original, vim.fn.readfile(extra, "b"))
    -- The new layout has already been published. No lock should be held
    -- while staging the companion, so a new save can repair the pair.
    finish(spawn("replace"))
    restored("C", "replace")
  end)

  it("cleans up after a failed extra-command write and preserves the previous file", function()
    local extra = dir .. "/sessions/Examplex.vim"
    local original = vim.fn.readfile(extra, "b")
    finish(spawn("fail-extra"))
    assert.same(original, vim.fn.readfile(extra, "b"))
    assert.same({ "Example.vim", "Examplex.vim" }, vim.fn.readdir(dir .. "/sessions"))
  end)

  it("discards staged extra commands after another editor replaces the layout", function()
    pause_writer("delay-extra")
    finish(spawn("replace"))
    barrier.publish(dir .. "/go", "go")
    finish(job)
    job = nil
    restored("C", "replace")
    assert.same({ "Example.vim", "Examplex.vim" }, vim.fn.readdir(dir .. "/sessions"))
  end)

  for _, operation in ipairs({ "extra-error", "shada-error" }) do
    it("reports " .. operation .. " after publication and preserves prior commands", function()
      local extra = dir .. "/sessions/Examplex.vim"
      local previous = vim.fn.readfile(extra, "b")
      finish(spawn(operation))
      assert.same(previous, vim.fn.readfile(extra, "b"))
      restored("C", "first")
    end)
  end

  it("honors picker restore options and preserves manual identity on a veto", function()
    finish(spawn("alternate"))
  end)

  it("still publishes and runs post hooks when SessionWritePre is unavailable", function()
    finish(spawn("no-pre-event"))
    restored("C", "no-pre-event")
  end)

  it("tracks the full active path for a relative session directory", function()
    finish(spawn("relative-root"))
  end)

  it("passes a spaced name to extra collectors and restores multiline data", function()
    finish(spawn("named-data"))
  end)

  it("rejects reentrant saves without losing the outer publication", function()
    finish(spawn("reenter"))
    restored("C", "reenter")
  end)

  if vim.fn.has("win32") == 0 then
    it("preserves private layout permissions and refuses to write through a symlink", function()
      local path = dir .. "/sessions/Example.vim"
      assert.equals(1, vim.fn.setfperm(path, "rw-------"))
      finish(spawn("replace"))
      assert.equals("rw-------", vim.fn.getfperm(path))
      local target = dir .. "/saved.vim"
      assert(vim.uv.fs_rename(path, target))
      assert(vim.uv.fs_symlink(target, path))
      local before = vim.fn.readfile(target, "b")
      finish(spawn("symlink"))
      assert.equals(target, vim.uv.fs_readlink(path))
      assert.same(before, vim.fn.readfile(target, "b"))
    end)
  end

  it("rejects a partial script even when the editor command returned normally", function()
    finish(spawn("partial"))
    restored("A|B", "first")
  end)

  if vim.fn.has("win32") == 0 then
    it("keeps private extra-command permissions and refuses read-only targets", function()
      local extra = dir .. "/sessions/Examplex.vim"
      assert.equals(1, vim.fn.setfperm(extra, "rw-------"))
      finish(spawn("replace"))
      assert.equals("rw-------", vim.fn.getfperm(extra))
      assert.equals(1, vim.fn.setfperm(extra, "r--------"))
      local original = vim.fn.readfile(extra, "b")
      finish(spawn("readonly-extra"))
      assert.same(original, vim.fn.readfile(extra, "b"))
    end)
  end

  it("lets two writers finish independently, with the last rename winning", function()
    pause_writer()
    finish(spawn("replace"))
    restored("C", "replace")
    barrier.publish(dir .. "/go", "go")
    finish(job)
    job = nil
    restored("D", "slow")
  end)

  it("cancels deletion if another editor replaced the script during pre_delete", function()
    pause_writer("slow-delete")
    finish(spawn("replace"))
    barrier.publish(dir .. "/go", "go")
    finish(job)
    job = nil
    restored("C", "replace")
  end)

  it("runs one writer per save and protects unsaved edits across a global cd", function()
    finish(spawn("switch", "tests/fixtures/session_transition.lua"))
  end)

  it("preserves the live global and window-local argument lists", function()
    finish(spawn("args"))
  end)

  it("keeps an existing companion when the new name would overwrite it", function()
    finish(spawn("suffix"))
    restored("A|B", "first")
  end)

  it("leaves both legacy layouts untouched when their names collide", function()
    local base = dir .. "/sessions/Example"
    local original = vim.fn.readfile(base .. ".vim")
    vim.fn.writefile(original, base .. "x.vim")
    finish(spawn("collision"))
    assert.same(original, vim.fn.readfile(base .. ".vim"))
    assert.same(original, vim.fn.readfile(base .. "x.vim"))
  end)

  it("protects adjacent layouts with unusual or interrupted SessionLoad assignments", function()
    local base = dir .. "/sessions/Example"
    local original = vim.fn.readfile(base .. ".vim", "b")
    for _, legacy in ipairs({
      { "let SessionLoad=1", "unlet SessionLoad" },
      { 'let SessionLoad = 1 " annotated', "unlet SessionLoad" },
      { "let SessionLoad =" },
    }) do
      vim.fn.writefile(legacy, base .. "x.vim")
      finish(spawn("collision"))
      assert.same(original, vim.fn.readfile(base .. ".vim", "b"))
      assert.same(legacy, vim.fn.readfile(base .. "x.vim"))
    end
  end)

  it("lets the backend delete a legacy layout without deleting a second layout", function()
    local base = dir .. "/sessions/Example"
    local original = vim.fn.readfile(base .. ".vim")
    vim.fn.writefile(original, base .. "x.vim")
    finish(spawn("delete"))
    assert.equals(0, vim.fn.filereadable(base .. ".vim"))
    assert.same(original, vim.fn.readfile(base .. "x.vim"))
  end)

  it("rechecks a replacement made read-only by SessionWritePre", function()
    local path = dir .. "/sessions/Example.vim"
    local ok, err = pcall(finish, spawn("readonly"))
    vim.fn.setfperm(path, "rw-------")
    assert.is_true(ok, tostring(err))
    assert.same({ "replacement" }, vim.fn.readfile(path))
  end)

  it("keeps both live tabs when a pre-restore hook replaces the target", function()
    finish(spawn("replace-restore"))
  end)

  it("rejects a nonempty native script truncated after the layout teardown", function()
    vim.fn.writefile(
      { "let SessionLoad = 1", "silent only", "silent tabonly" },
      dir .. "/sessions/Example.vim"
    )
    finish(spawn("truncated"))
  end)

  it("checks bounded script edges and accepts CRLF or a custom script", function()
    local path = dir .. "/sessions/Large.vim"
    vim.fn.writefile({
      "let SessionLoad = 1\r",
      '" ' .. string.rep("x", 256 * 1024) .. "\r",
      "unlet SessionLoad\r",
      '" vim: set ft=vim :\r',
    }, path)
    finish(spawn("validate"))
  end)

  it("keeps both tabs when a write stopped within the native header", function()
    local path = dir .. "/sessions/Example.vim"
    -- A bare :let can succeed after the backend already cleared both tabs.
    vim.fn.writefile({ "let" }, path, "b")
    finish(spawn("truncated"))
  end)

  it("rejects a legacy empty session before clearing the current layout", function()
    vim.fn.writefile({}, dir .. "/sessions/Example.vim")
    finish(spawn("empty"))
  end)
end)
