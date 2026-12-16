describe("persistent breakpoint lifecycle", function()
  local dap = require("dap")
  local Store = require("persistent-breakpoints.store")
  local api, root, cwd, buffers, notices, notify, input
  local function buffer(name)
    local buf = vim.api.nvim_create_buf(true, false)
    buffers[#buffers + 1] = buf
    vim.api.nvim_buf_set_name(buf, root .. "/" .. name)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "a", "b", "c", "d", "e" })
    vim.api.nvim_set_current_buf(buf)
    return buf
  end
  local function reset()
    pcall(vim.api.nvim_del_augroup_by_name, "persistent_breakpoints")
    package.loaded["persistent-breakpoints.core"] = nil
    api = require("persistent-breakpoints.core")
    package.loaded["persistent-breakpoints.api"] = nil
  end
  before_each(function()
    pcall(vim.api.nvim_del_augroup_by_name, "persistent_breakpoints")
    cwd, root = vim.fn.getcwd(), vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    vim.api.nvim_set_current_dir(root)
    buffers, notices = {}, {}
    notify = vim.notify
    input = vim.fn.input
    vim.notify = function(msg)
      notices[#notices + 1] = msg
    end
    dap.clear_breakpoints()
    reset()
    api.setup({ directory = root .. "/store" })
  end)
  after_each(function()
    pcall(vim.api.nvim_del_augroup_by_name, "persistent_breakpoints")
    dap.sessions()[98765] = nil
    dap.listeners.before.event_stopped["dap.run_to_cursor"] = nil
    for _, event in ipairs({ "event_stopped", "event_terminated", "event_exited", "disconnect" }) do
      dap.listeners.after[event].persistent_breakpoints = nil
    end
    dap.clear_breakpoints()
    for _, buf in ipairs(buffers) do
      if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_delete(buf, { force = true }) end
    end
    vim.api.nvim_set_current_dir(cwd)
    vim.notify = notify
    vim.fn.input = input
    vim.fn.delete(root, "rf")
  end)
  local function points(buf)
    return require("dap.breakpoints").get()[buf] or {}
  end
  local function restart()
    dap.clear_breakpoints()
    reset()
    api.setup({ directory = root .. "/store" })
  end
  local function mappings()
    local keys = {}
    for _, key in ipairs(dofile(cwd .. "/lua/plugins/dap.lua")[1].keys) do
      keys[key[1]] = key[2]
    end
    return keys
  end

  it("leaves temporary Run to Cursor signs alone for both prompted mappings", function()
    local buf, keys = buffer("temporary.cpp"), mappings()
    dap.set_breakpoint()
    dap.listeners.before.event_stopped["dap.run_to_cursor"] = function() end
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    vim.fn.input = function()
      return "answer"
    end
    keys["<leader>dB"]()
    keys["<leader>dP"]()
    assert.equals(1, #points(buf))
    assert.equals(1, points(buf)[1].line)
    assert.matches("Run to Cursor", table.concat(notices, "\n"))
  end)

  it("cancels a partial condition on Escape and rejects a changed prompt target", function()
    local other, buf, keys = buffer("other.cpp"), buffer("original.cpp"), mappings()
    local prompts = 0
    vim.fn.input = function(opts)
      prompts = prompts + 1
      if prompts == 1 then return "x > 0" end
      return type(opts) == "table" and opts.cancelreturn or ""
    end
    keys["<leader>dB"]()
    assert.equals(0, #points(buf))
    vim.fn.input = function()
      vim.api.nvim_set_current_buf(other)
      return "x={x}"
    end
    keys["<leader>dP"]()
    assert.equals(0, #points(other))
    assert.equals(0, #points(buf))
  end)

  it("keeps mapped prompts, cancel semantics, F9 and clear behavior", function()
    local keys = mappings()
    local buf = buffer("mapped.cpp")
    local answers = { "", "" }
    vim.fn.input = function()
      return table.remove(answers, 1)
    end
    keys["<leader>dB"]()
    assert.equals(0, #points(buf))
    answers = { "x>0", ">=5" }
    keys["<leader>dB"]()
    assert.equals(">=5", points(buf)[1].hitCondition)
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    answers = { "x={x}" }
    keys["<leader>dP"]()
    assert.equals("x={x}", points(buf)[2].logMessage)
    keys["<F9>"]()
    assert.equals(1, #points(buf))
    keys["<leader>db"]()
    assert.equals(2, #points(buf))
    keys["<leader>dX"]()
    restart()
    assert.equals(0, #points(buf))
  end)
  it("protects an unopened file from mapped edits after a buffer-only rename", function()
    local a, b = root .. "/a.py", root .. "/b.py"
    vim.fn.writefile({ "source", "second" }, a)
    vim.fn.writefile({ "other", "destination" }, b)
    local disk = Store.new(root .. "/store", root)
    local saved = {
      [a] = { { line = 1, condition = "A" } },
      [b] = { { line = 2, condition = "B", hitCondition = "5" } },
    }
    assert(disk.load())
    assert(disk.save(saved))
    restart()
    vim.cmd.edit("a.py")
    local buf, keys = vim.api.nvim_get_current_buf(), mappings()
    buffers[#buffers + 1] = buf
    assert.equals(0, vim.fn.bufloaded(b))
    vim.cmd("file b.py")
    keys["<F9>"]()
    assert.equals("A", points(buf)[1].condition)
    assert.is_false(require("persistent-breakpoints.api").store_breakpoints())
    assert.matches("a.py.-b.py.-:file", table.concat(notices))
    assert.same(saved, vim.json.decode(vim.fn.readfile(disk.path)[1]).breakpoints)
    vim.cmd.bwipeout()
    vim.cmd.edit("b.py")
    local reopened = vim.api.nvim_get_current_buf()
    buffers[#buffers + 1] = reopened
    assert.equals(1, #points(reopened))
    assert.equals(2, points(reopened)[1].line)
    assert.equals("B", points(reopened)[1].condition)
    assert.equals("5", points(reopened)[1].hitCondition)
  end)

  it("exports a mapped breakpoint to a new recovery file", function()
    local buf = buffer("recovery.cpp")
    for _, key in ipairs(dofile(cwd .. "/lua/plugins/dap.lua")[1].keys) do
      if key[1] == "<F9>" then key[2]() end
    end
    vim.cmd("PBExport recovery\\ snapshot.json")
    local raw = vim.fn.readfile(root .. "/recovery snapshot.json")
    local data = vim.json.decode(table.concat(raw, "\n"))
    assert.same({ { line = 1 } }, data[vim.api.nvim_buf_get_name(buf)])
  end)

  it("exports the original project after a conflicting clear and project switch", function()
    local buf = buffer("pending.cpp")
    local name = vim.api.nvim_buf_get_name(buf)
    api.toggle()
    local winner = Store.new(root .. "/store", root)
    assert(winner.load())
    assert(winner.save({ [name] = { { line = 4 } } }))
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    api.toggle()
    assert.is_false(api.clear())
    vim.fn.mkdir(root .. "/other")
    vim.api.nvim_set_current_dir(root .. "/other")
    assert.is_false(api.refresh())
    local export = root .. "/other/recovery.json"
    vim.fn.writefile({ "keep" }, export)
    assert.is_false(pcall(vim.cmd, "PBExport recovery.json"))
    assert.same({ "keep" }, vim.fn.readfile(export))
    vim.cmd("PBExport retry.json")
    local saved = vim.json.decode(table.concat(vim.fn.readfile("retry.json"), "\n"))
    assert.same({ { line = 1 }, { line = 2 } }, saved[name])
    assert.same({ { line = 4 } }, assert(winner.load())[name])
  end)

  it("migrates legacy fields on a mapped edit and keeps the original file", function()
    local buf = buffer("legacy.cpp")
    local name = vim.api.nvim_buf_get_name(buf)
    local dir = root .. "/store"
    vim.fn.mkdir(dir, "p")
    local cwd_key = vim.fn.getcwd():gsub(vim.fn.has("win32") == 1 and "[:/\\]" or "/", "_")
    local legacy = dir .. "/" .. cwd_key .. ".json"
    local raw = vim.json.encode({
      [name] = { { line = 1, condition = "x", hitCondition = "5", logMessage = "{x}" } },
    })
    vim.fn.writefile({ raw }, legacy)
    restart()
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    for _, key in ipairs(dofile(cwd .. "/lua/plugins/dap.lua")[1].keys) do
      if key[1] == "<F9>" then key[2]() end
    end
    local stored = Store.new(dir, root).load()
    assert.same(
      { { line = 1, condition = "x", hitCondition = "5", logMessage = "{x}" }, { line = 2 } },
      stored[name]
    )
    assert.same({ raw }, vim.fn.readfile(legacy))
    restart()
    assert.equals(2, #points(buf))
  end)

  it("keeps malformed bytes and exports a mapped edit before recovery", function()
    local buf = buffer("recover.cpp")
    local name = vim.api.nvim_buf_get_name(buf)
    local dir = root .. "/store"
    vim.fn.mkdir(dir, "p")
    local path = Store.new(dir, root).path
    vim.fn.writefile({ "{broken" }, path)
    restart()
    for _, key in ipairs(dofile(cwd .. "/lua/plugins/dap.lua")[1].keys) do
      if key[1] == "<F9>" then key[2]() end
    end
    assert.same({ "{broken" }, vim.fn.readfile(path))
    assert.is_truthy(table.concat(notices, "\n"):lower():find("store left untouched", 1, true))
    assert.is_truthy(table.concat(notices, "\n"):find("repair it before saving", 1, true))
    vim.cmd("PBExport recovered.json")
    local pending = vim.json.decode(vim.fn.readfile("recovered.json")[1])
    assert.same({ { line = 1 } }, pending[name])
    vim.fn.writefile(
      { vim.json.encode({ version = 1, root = Store.identity(root), breakpoints = pending }) },
      path
    )
    assert.is_false(require("persistent-breakpoints.api").store_breakpoints())
    restart()
    assert.equals(1, points(buf)[1].line)
  end)

  it("restores files loaded after setup without duplicating session restoration", function()
    local path = root .. "/late.cpp"
    local disk = Store.new(root .. "/store", root)
    disk.load()
    assert.is_true(disk.save({ [path] = { { line = 2, hitCondition = "3" } } }))
    restart()
    vim.fn.writefile({ "a", "b" }, path)
    vim.cmd.edit({ args = { path }, magic = { file = false } })
    local buf = vim.api.nvim_get_current_buf()
    buffers[#buffers + 1] = buf
    assert.equals(2, points(buf)[1].line)
    vim.api.nvim_exec_autocmds("SessionLoadPost", {})
    assert.equals(1, #points(buf))
  end)
end)
