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
    vim.api.nvim_create_autocmd("SwapExists", { callback = function() vim.v.swapchoice = "e" end })
    vim.cmd.edit({ args = { file }, magic = { file = false } })
    if line then vim.api.nvim_buf_set_lines(0, 0, -1, false, { line }) end
    vim.cmd.preserve()
    return vim.fn.swapname("%")
  ]],
    { root, file, line }
  )
  return job, vim.fs.normalize(swap, { plain = true })
end

local function recover(swap, expected)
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
  assert(
    vim.fn.readfile(root .. "/recovered")[1] == (expected or "later checkpoint"),
    result.stderr
  )
  assert(vim.fn.readfile(file)[1] == "on disk")
end

local function exercise(command, fault)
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
    if fault ~= "late" then assert(uv.fs_rename(path, root .. "/old")) end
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
  local held
  owner[key] = function(public, target, ...)
    if writer and fault == "restore" then
      assert(uv.fs_lstat(public).type == "directory")
      assert(not uv.fs_open(public, "wx", 384), "another writer could claim the guarded name")
      held = target
      return nil, "injected restore failure"
    end
    if not writer and fault ~= "late" then replace() end
    return operation(public, target, ...)
  end
  local unlink = uv.fs_unlink
  uv.fs_unlink = function(name)
    assert(vim.fs.normalize(name, { plain = true }) ~= path, "public swap unlink")
    if fault == "late" then replace() end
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
  assert((notice:find("removed 1 swap file", 1, true) ~= nil) == (fault == "late"), notice)
  local peer, alternate
  if fault == "restore" then
    assert(held and notice:find(held, 1, true), notice)
    vim.cmd.SwapClean()
    assert(notice:find(vim.fs.dirname(held), 1, true), notice)
    -- Even Edit Anyway cannot reuse the displaced writer's public name.
    peer, alternate = start("third editor")
    assert(alternate ~= path and vim.fn.swapinfo(alternate).pid == vim.fn.jobpid(peer))
  end
  local info = vim.fn.swapinfo(held or path)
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
  recover(held or path)
  if held then
    stop(peer)
    recover(alternate, "third editor")
    assert(unlink(alternate))
    assert(uv.fs_rmdir(path))
    assert(unlink(held))
    assert(uv.fs_rmdir(vim.fs.dirname(held)))
  else
    assert(unlink(path))
  end
  if fault ~= "late" then assert(unlink(root .. "/old")) end
end

-- On Windows there is no staged file. Kill a cleaner with its exclusive
-- handle open, then make sure a fresh cleaner can delete that same swap.
local function interrupted_handle(path)
  local finish = root .. "/locked"
  local result = vim
    .system({ vim.v.progpath, "--headless", "-u", "NONE", "-i", "NONE", "-l", "-", path, finish }, {
      stdin = [[
      vim.opt.rtp:prepend(vim.fn.getcwd())
      local owner = require("config.swap_ownership")
      local path, finish = arg[1], arg[2]
      local before, info = vim.uv.fs_lstat(path), vim.fn.swapinfo(path)
      vim.fn.swapinfo = function()
        assert(vim.fn.writefile({"locked"}, finish) == 0)
        vim.uv.kill(vim.fn.getpid(), 9)
      end
      owner.remove(path, before, info)
    ]],
    })
    :wait(10000)
  assert(vim.fn.filereadable(finish) == 1, result.stderr)
  assert(vim.fn.swapinfo(path).dirty == 0, "interrupted handle removed the swap")
end

local ok, err = xpcall(function()
  exercise("SwapClean")
  exercise("SwapDelete")
  if vim.fn.has("win32") == 0 then
    exercise("SwapClean", "late")
    exercise("SwapDelete", "restore")
  end
  local stale, path = start()
  stop(stale)
  if vim.fn.has("win32") == 1 then interrupted_handle(path) end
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
