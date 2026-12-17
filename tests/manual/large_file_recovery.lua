-- Run from the repository root. Pass a baseline checkout and a pair count.
-- Only the large-file and swap handlers run. Time each phase after setup,
-- including scheduled work, in a new process with the same synthetic input.
local function measure(fn)
  local start = vim.uv.hrtime()
  fn()
  local done = false
  vim.schedule(function()
    done = true
  end)
  assert(vim.wait(30000, function()
    return done
  end, 1))
  return (vim.uv.hrtime() - start) / 1e6
end

if arg[1] == "sample" then
  local checkout, policy, file = arg[2], arg[3], arg[4]
  vim.opt.rtp:prepend(checkout)
  vim.o.updatecount = 200 -- -l normally disables swap
  vim.o.directory = vim.fs.dirname(file) .. "//"
  if policy ~= "base" then
    require("config.settings").configure({ big_file = { recovery = policy } })
  end
  require("config.autocmds.swap")
  require("config.autocmds.bigfile")
  local open = measure(function()
    vim.cmd.edit({ args = { file } })
  end)
  local large = assert(vim.uv.fs_stat(file)).size > 1048576
  assert((vim.fn.swapname("%") ~= "") == (not large or policy == "always"))
  local first = measure(function()
    vim.api.nvim_buf_set_lines(0, 0, 1, false, { "first" })
  end)
  assert((vim.fn.swapname("%") ~= "") == (not large or policy == "always" or policy == "on_edit"))
  local more = measure(function()
    for i = 1, 100 do
      vim.api.nvim_buf_set_lines(0, i, i + 1, false, { "next" })
    end
  end)
  io.stdout:write(("%.4f,%.4f,%.4f"):format(open, first, more))
  return
end

local baseline = vim.fs.abspath(assert(arg[1], "pass the baseline checkout"))
local count = tonumber(arg[2]) or 11
local dir = vim.fs.normalize(vim.fn.tempname())
vim.fn.mkdir(dir, "p")
local script = debug.getinfo(1, "S").source:sub(2)
local function compare()
  local input = dir .. "/large.txt"
  local block = (string.rep("x", 127) .. "\n"):rep(8192)
  local modes = { "base", "never", "on_edit", "always" }
  io.stdout:write("MiB,round,policy,open_ms,first_ms,next100_ms\n")
  for _, size in ipairs({ 1, 10, 32 }) do
    local f = assert(io.open(input, "wb"))
    for _ = 1, size do
      assert(f:write(block))
    end
    assert(f:close())
    -- Warm the filesystem once per variant, then rotate the starting mode.
    for round = 0, count do
      for offset = 0, #modes - 1 do
        local policy = modes[1 + (round + offset) % #modes]
        local checkout = policy == "base" and baseline or vim.fn.getcwd()
        local result = vim
          .system({
            vim.v.progpath,
            "--headless",
            "-u",
            "NONE",
            "-i",
            "NONE",
            "-l",
            script,
            "sample",
            checkout,
            policy,
            input,
          })
          :wait(60000)
        assert(result.signal == 0 and result.code == 0, result.stderr)
        if round > 0 then
          io.stdout:write(("%d,%d,%s,%s\n"):format(size, round, policy, result.stdout))
        end
      end
    end
  end
end
local ok, err = xpcall(compare, debug.traceback)
vim.fn.delete(dir, "rf")
assert(ok, err)
