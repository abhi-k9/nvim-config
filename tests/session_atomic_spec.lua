-- Run writers outside the spec editor so termination really interrupts a save.
-- Keep every path, even the session root, local to this test.
describe("session replacement", function()
  local dir, child, job
  local script = [=[
    local root, host, backend, operation = unpack(arg)
    vim.opt.rtp:prepend(host)
    vim.opt.rtp:prepend(backend)
    vim.api.nvim_set_current_dir(root)
    vim.o.swapfile = false
    vim.o.sessionoptions = "buffers,curdir,tabpages"
    local session = require("auto-session")
    local posts, events = {}, {}
    -- Exercise the shipped registration order. The command captures the
    -- function that is installed when setup runs.
    local spec = dofile(host .. "/lua/plugins/session.lua")
    spec.config(spec,{
      root_dir = root .. "/sessions/",
      auto_save = false,
      auto_restore = false,
      save_extra_cmds = {function() return "let g:SavedBy = '" .. operation .. "'" end},
      post_save_cmds = {function(name)
        table.insert(posts,{name, vim.v.this_session})
      end},
    })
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
    if operation == "restore" then
      assert(session.restore_session(name))
      vim.fn.writefile({layout(),vim.g.SavedBy},"result")
      return
    end
    if operation == "empty" then
      vim.cmd.edit("A")
      vim.cmd.tabedit("B")
      assert(not session.restore_session(name))
      assert(layout() == "A|B")
      return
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
      vim.api.nvim_create_autocmd("SessionWritePre",{once=true,callback=function()
        vim.fn.writefile({"ready"}, "ready")
        assert(vim.wait(20000, function() return vim.fn.filereadable("go") == 1 end))
      end})
    elseif operation == "partial" then
      local command = vim.cmd
      vim.cmd = function(cmd)
        local result = command(cmd)
        if cmd:find("mksession!", 1, true) then
          vim.fn.writefile({"let SessionLoad = 1"},vim.v.this_session)
        end
        return result
      end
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
    local saved = session.save_session(name)
    if operation == "fail" or operation == "partial" then
      assert(saved == false and vim.v.this_session == initial)
      assert(#posts == 0 and #events == 0)
    else
      assert(saved and vim.v.this_session == path)
      assert(vim.deep_equal(posts,{{name,path}}))
      assert(vim.deep_equal(events,{path}))
    end
  ]=]

  local function spawn(action)
    return vim.system({
      vim.v.progpath,
      "--headless",
      "--noplugin",
      "-i",
      "NONE",
      "-u",
      "NONE",
      "-l",
      child,
      dir,
      vim.fn.stdpath("config"),
      require("lazy.core.config").plugins["auto-session"].dir,
      action,
    }, { text = true })
  end

  local function finish(process)
    local result = process:wait(15000)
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
    if job and not job:is_closing() then
      job:kill(9)
      job:wait(5000)
    end
    job = nil
    vim.fn.delete(dir, "rf")
  end)

  local function pause_writer(action)
    job = spawn(action or "slow")
    assert.is_true(vim.wait(10000, function()
      return vim.fn.filereadable(dir .. "/ready") == 1
    end))
  end

  it("restores both original tabs after killing an overwrite, then replaces them", function()
    pause_writer()
    job:kill(9)
    job:wait(5000)
    job = nil
    restored("A|B", "first")
    finish(spawn("replace"))
    restored("C", "replace")
  end)

  for _, action in ipairs({ "command", "mapping" }) do
    it("survives an interrupted save through the " .. action, function()
      pause_writer(action)
      job:kill(9)
      job:wait(5000)
      job = nil
      restored("A|B", "first")
    end)
  end

  it("keeps the script and companion and suppresses success hooks on a failed rename", function()
    finish(spawn("fail"))
    restored("A|B", "first")
    assert.same({ "Example.vim", "Examplex.vim" }, vim.fn.readdir(dir .. "/sessions"))
  end)

  it("rejects a partial script even when the editor command returned normally", function()
    finish(spawn("partial"))
    restored("A|B", "first")
  end)

  it("lets two writers finish independently, with the last rename winning", function()
    pause_writer()
    finish(spawn("replace"))
    restored("C", "replace")
    vim.fn.writefile({ "go" }, dir .. "/go")
    finish(job)
    job = nil
    restored("D", "slow")
  end)

  it("rejects a legacy empty session before clearing the current layout", function()
    vim.fn.writefile({}, dir .. "/sessions/Example.vim")
    finish(spawn("empty"))
  end)
end)
