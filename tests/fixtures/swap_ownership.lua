-- Run with -u NONE -i NONE. All writers and swaps belong to this fixture.
vim.opt.rtp:prepend(vim.fn.getcwd())
-- luacheck: ignore 122 (only this isolated test process installs boundary probes)
local uv = vim.uv
local root = vim.fs.normalize(vim.fn.tempname())
assert(vim.fn.mkdir(root, "p") == 1)
local file = root .. "/draft # [x].txt"
assert(vim.fn.writefile({ "on disk" }, file) == 0)
vim.o.directory = root .. "//"
require("config.swap_commands")()
local jobs = {}
local notice
vim.notify = function(msg)
  notice = msg
end

local function stop(job)
  assert(uv.kill(vim.fn.jobpid(job), 9))
  assert(vim.fn.jobwait({ job }, 5000)[1] ~= -1)
  jobs[job] = nil
end

local function start(line)
  local job = vim.fn.jobstart(
    { vim.v.progpath, "--headless", "--embed", "-u", "NONE", "-i", "NONE" },
    { rpc = true }
  )
  assert(job > 0)
  jobs[job] = true
  local swap = vim.rpcrequest(
    job,
    "nvim_exec_lua",
    [[
    local root, file, line = ...
    vim.o.directory = root .. "//"
    vim.cmd.edit({ args = { file }, magic = { file = false } })
    if line then vim.api.nvim_buf_set_lines(0, 0, -1, false, { line }) end
    vim.cmd.preserve()
    return vim.fn.swapname("%")
  ]],
    { root, file, line }
  )
  return job, vim.fs.normalize(swap, { plain = true })
end

local function recover(swap)
  vim.fn.delete(root .. "/recovered")
  local result = vim
    .system({
      vim.v.progpath,
      "--headless",
      "-u",
      "NONE",
      "-i",
      "NONE",
      "-r",
      swap,
      "+lua vim.fn.writefile(vim.api.nvim_buf_get_lines(0,0,-1,false),vim.env.SWAP_RESULT)",
      "+qa!",
    }, { env = { SWAP_RESULT = root .. "/recovered" } })
    :wait(10000)
  assert(result.code == 0, result.stderr)
  assert(vim.fn.readfile(root .. "/recovered")[1] == "later checkpoint", result.stderr)
  assert(vim.fn.readfile(file)[1] == "on disk")
end

local function exercise(command)
  local stale, path = start()
  stop(stale)
  assert(vim.fn.swapinfo(path).dirty == 0)
  local confirmed, writer = false, nil
  vim.fn.confirm = function(_, _, default)
    assert(default == 2)
    confirmed = true
    return 1
  end

  local function replace()
    assert(confirmed)
    assert(uv.fs_rename(path, root .. "/old"))
    local replacement
    writer, replacement = start("live draft")
    assert(replacement == path)
    local header = vim.fn.swapinfo(path)
    assert(header.pid == vim.fn.jobpid(writer) and header.dirty == 1)
  end

  -- Pause immediately before acquiring the directory entry or Windows handle.
  -- The original commands performed a public unlink at this boundary.
  local owner = require("config.swap_ownership")
  local key = vim.fn.has("win32") == 1 and "delete_windows" or "exchange"
  local operation = assert(owner[key], "native ownership primitive missing")
  owner[key] = function(...)
    if not writer then replace() end
    return operation(...)
  end
  local unlink = uv.fs_unlink
  uv.fs_unlink = function(name)
    if vim.fs.normalize(name, { plain = true }) == path then error("public swap unlink") end
    return unlink(name)
  end
  local ok, err = pcall(
    vim.api.nvim_cmd,
    { cmd = command, args = command == "SwapDelete" and { path } or {} },
    {}
  )
  uv.fs_unlink = unlink
  owner[key] = operation
  assert(ok, err)
  assert(writer, "did not reach the ownership boundary")
  assert(notice and not notice:find("removed 1 swap file", 1, true), notice)
  local info = vim.fn.swapinfo(path)
  assert(
    info.pid == vim.fn.jobpid(writer) and info.dirty == 1,
    command .. " removed the live replacement"
  )
  vim.rpcrequest(
    writer,
    "nvim_exec_lua",
    [[
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "later checkpoint" })
    vim.cmd.preserve()
  ]],
    {}
  )
  stop(writer)
  recover(path)
  assert(unlink(path))
  assert(unlink(root .. "/old"))
end

local ok, err = xpcall(function()
  exercise("SwapClean")
  exercise("SwapDelete")
  local stale, path = start()
  stop(stale)
  vim.cmd.SwapClean()
  assert(not uv.fs_lstat(path), notice)
  stale, path = start("reviewed")
  stop(stale)
  vim.cmd.SwapClean()
  assert(vim.fn.swapinfo(path).dirty == 1)
  vim.api.nvim_cmd({ cmd = "SwapDelete", args = { path } }, {})
  assert(not uv.fs_lstat(path), notice)
end, debug.traceback)
for job in pairs(jobs) do
  vim.fn.jobstop(job)
  vim.fn.jobwait({ job }, 5000)
end
vim.fn.delete(root, "rf")
assert(ok, err)
print("Swap ownership and recovery passed")
