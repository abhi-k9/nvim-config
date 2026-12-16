-- Also runs without plugins on native runners. Only kill the child we started,
-- after its first scheduled edit checkpoint, without a graceful swap cleanup.
local dir = vim.fs.normalize(vim.fn.tempname())
vim.fn.mkdir(dir, "p")
local file = dir .. "/large log.txt"
local editors = {}

local function run(editor, code, ...)
  return vim.rpcrequest(editor, "nvim_exec_lua", code, { ... })
end

local function open()
  local editor = vim.fn.jobstart(
    { vim.v.progpath, "--headless", "--embed", "-u", "NONE", "-i", "NONE" },
    { rpc = true }
  )
  assert(editor > 0)
  editors[editor] = true
  run(
    editor,
    [[
    local dir, path = ...
    vim.opt.rtp:prepend(vim.fn.getcwd())
    vim.o.directory = dir .. "//"
    require("config.settings").configure({ big_file = { recovery = "on_edit" } })
    require("config.autocmds.swap")
    require("config.autocmds.bigfile")
    vim.fn.confirm = function() return 2 end -- Open stale swaps read-only.
    vim.cmd.edit({ args = { path } })
    assert(vim.b.big_file and vim.fn.swapname("%") == "")
  ]],
    dir,
    file
  )
  return editor
end

local function exercise()
  local lines = vim.fn["repeat"]({ string.rep("x", 127) }, 8193)
  assert(vim.fn.writefile(lines, file) == 0)
  -- OptionSet only runs after startup. Use an embedded editor instead of
  -- the spec runner, which can execute its entire suite before VimEnter.
  run(
    open(),
    [[
    assert(vim.v.vim_did_enter == 1)
    vim.api.nvim_buf_set_lines(0, 0, 1, false, { "private draft" })
    vim.cmd("setlocal noswapfile")
    local ready = false
    vim.schedule(function() ready = true end)
    assert(vim.wait(3000, function() return ready end, 1))
    assert(vim.bo.modified and not vim.bo.swapfile and vim.fn.swapname("%") == "")
  ]]
  )
  local owner = open()
  -- An automatic reload can detach a listener after BufReadPost. Start
  -- typing in Insert mode and crash without ever leaving that mode.
  lines[2] = "external change"
  assert(vim.fn.writefile(lines, file) == 0)
  run(
    owner,
    [[
    vim.bo.autoread = true
    vim.cmd.checktime()
    assert(vim.fn.getline(2) == "external change" and vim.fn.swapname("%") == "")
  ]]
  )
  local peer = open()
  assert(vim.rpcrequest(owner, "nvim_input", "iZ") == 2)
  assert(
    vim.wait(3000, function()
      return run(owner, 'return vim.fn.swapname("%") ~= ""')
    end, 10),
    "First insert after automatic reload did not create a swap"
  )
  assert(run(owner, 'return vim.fn.mode() == "i" and vim.fn.getline(1):sub(1,1) == "Z"'))
  local swap = run(owner, 'return vim.fn.swapname("%")')
  assert(vim.fn.swapinfo(swap).dirty == 1)
  -- Both readers opened before the first writer took ownership.
  run(
    peer,
    [[
    vim.api.nvim_buf_set_lines(0, 0, 1, false, { "peer draft" })
    assert(vim.wait(3000, function() return vim.bo.readonly end, 1))
    assert(vim.bo.modified and vim.fn.getline(1) == "peer draft")
    assert(vim.fn.swapname("%") == "")
  ]]
  )
  assert(vim.fn.swapinfo(swap).pid == vim.fn.jobpid(owner))
  assert(run(open(), "return vim.bo.readonly"))
  assert(vim.uv.kill(vim.fn.jobpid(owner), 9))
  assert(vim.fn.jobwait({ owner }, 5000)[1] ~= -1)
  editors[owner] = nil
  assert(run(open(), "return vim.bo.readonly"))
  assert(vim.fn.swapinfo(swap).dirty == 1)
  local recovered = dir .. "/recovered.txt"
  local result = vim
    .system({
      vim.v.progpath,
      "--headless",
      "-u",
      "NONE",
      "-i",
      "NONE",
      "--cmd",
      'lua vim.o.directory = vim.env.TEST_SWAP_DIR .. "//"',
      "-r",
      file,
      "+lua vim.cmd.write({args={vim.env.TEST_RECOVERED}})",
      "+qa!",
    }, { env = { TEST_SWAP_DIR = dir, TEST_RECOVERED = recovered } })
    :wait(15000)
  assert(result.code == 0, result.stderr)
  local function bytes(path)
    return table.concat(vim.fn.readfile(path, "b"), "\n")
  end
  local original = bytes(file)
  assert(original == table.concat(lines, "\n") .. "\n")
  lines[1] = "Z" .. lines[1]
  assert(bytes(recovered) == table.concat(lines, "\n") .. "\n")
end

local ok, err = xpcall(exercise, debug.traceback)
for editor in pairs(editors) do
  vim.fn.jobstop(editor)
  vim.fn.jobwait({ editor }, 5000)
end
vim.fn.delete(dir, "rf")
assert(ok, err)
