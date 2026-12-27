local probes = require("config.health_probes")

describe("health subprocess lifetime", function()
  local dir, system, search_path
  before_each(function()
    system, dir, search_path = vim.system, vim.fn.tempname(), vim.env.PATH
    vim.fn.mkdir(dir, "p")
  end)
  after_each(function()
    vim.system, vim.env.PATH = system, search_path
    vim.fn.delete(dir, "rf")
  end)

  it("closes active jobs on interruption and leaves queued work unstarted", function()
    local pending, started, closed = {}, 0, 0
    vim.system = function(_, opts)
      assert.equals(1500, opts.timeout)
      started = started + 1
      local job = {}
      pending[job] = true
      function job:close()
        closed = closed + 1
        pending[self] = false
      end
      function job:wait()
        if pending[self] then error("interrupted", 0) end
        assert.equals(4, closed)
        pending[self] = nil
      end
      return job
    end
    local batch = probes.new()
    for i = 1, 9 do
      batch.request(vim.v.progpath, "case" .. i)
    end
    assert.has_error(batch.run, "interrupted")
    assert.equals(4, started)
    assert.equals(4, closed)
    assert.is_nil(next(pending))
  end)

  local posix_it = vim.fn.has("win32") == 1 and pending or it
  local function program(name, lines)
    local path = dir .. "/" .. name
    vim.fn.writefile(vim.list_extend({ "#!/bin/sh" }, lines), path)
    assert(vim.fn.setfperm(path, "rwx------") == 1)
    return path
  end

  posix_it("rechecks a replaced interpreter when returning to a previous PATH", function()
    local tools = require("config.tooling")
    local bin = program("python3", { 'echo "$1" >> "$0.log"', "exit 1" })
    program("curl", { "exit 0" })
    vim.env.PATH = dir
    assert.is_false(tools.install_supported("debugpy"))
    assert.is_false(tools.install_supported("clang-format"))
    assert.same({ "-c" }, vim.fn.readfile(bin .. ".log"))
    vim.env.PATH = dir .. ":" .. dir .. "/other"
    assert.is_false(tools.install_supported("debugpy"))
    program("python3", { 'echo "$1" >> "$0.log"', "exit 0" })
    vim.env.PATH = dir
    assert.is_true(tools.install_supported("debugpy"))
    assert.same({ "-c", "-c", "-c" }, vim.fn.readfile(bin .. ".log"))
    vim.env.PATH = dir .. "/missing"
    assert.is_false(tools.install_supported("debugpy"))
    program("python3", { 'echo "$1" >> "$0.log"', "exit 1" })
    vim.env.PATH = dir
    assert.is_false(tools.install_supported("debugpy"))
    assert.equals(4, #vim.fn.readfile(bin .. ".log"))
  end)

  posix_it("rejects an interrupted Python install probe even with exit code zero", function()
    program("python3", { "kill -TERM $$" })
    program("curl", { "exit 0" })
    vim.env.PATH = dir
    local result = vim.system({ "python3", "-c", "pass" }):wait(1500)
    assert.equals(0, result.code)
    assert.equals(15, result.signal)
    assert.is_false(require("config.tooling").install_supported("debugpy"))
  end)

  posix_it("shares real aliases per argument set and forgets them on the next run", function()
    local path = program("python", { 'echo "$1" >> "$0.log"', 'echo "Python 3.14" >&2' })
    local alias = dir .. "/python3"
    assert(vim.uv.fs_symlink(path, alias))
    local batch = probes.new()
    local first = batch.request(path)
    assert.is_true(rawequal(first, batch.request(alias)))
    local imports = batch.request(path, "import venv")
    batch.run()
    assert.is_true(imports.ok)
    assert.equals("Python 3.14", first.version)
    assert.equals(2, #vim.fn.readfile(path .. ".log"))
    program("python", { 'echo "Python 3.15"' })
    batch = probes.new()
    local next_run = batch.request(alias)
    batch.run()
    assert.equals("Python 3.15", next_run.version)
  end)

  posix_it("reaps hanging executables and keeps a fast peer's result", function()
    local batch = probes.new()
    local hanging = program("slow", { 'echo $$ >> "$0.pids"', "exec sleep 30" })
    local slow = batch.request(hanging)
    local other = batch.request(hanging, "another probe")
    local fast = batch.request(program("fast", { "echo ready" }))
    batch.run()
    assert.equals("timed out", slow.failure)
    assert.equals("timed out", other.failure)
    assert.equals("ready", fast.version)
    local pids = vim.fn.readfile(hanging .. ".pids")
    assert.equals(2, #pids)
    for _, pid in ipairs(pids) do
      local _, _, code = vim.uv.kill(tonumber(pid), 0)
      assert.equals("ESRCH", code)
    end
  end)
end)
