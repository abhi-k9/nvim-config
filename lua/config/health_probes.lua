-- One report owns one queue. Collect requests in display order, run up to four
-- processes together, then render in the original order. Nothing survives a
-- change of PATH, tool installation or the next :checkhealth invocation.
local util = require("config.util")
local M = {}
local timeout, width = 1500, 4

local function run(queue)
  local active = {}
  local function finish()
    local item = active[1]
    local result = item.job:wait(timeout)
    table.remove(active, 1)
    if util.process_ok(result) then
      item.ok = true
      if item.node then
        item.version = vim.trim(result.stdout or "")
        return
      end
      -- Older Python interpreters report the version on stderr.
      for line in ((result.stdout or "") .. "\n" .. (result.stderr or "")):gmatch("[^\r\n]+") do
        if line:match("%S") then
          item.version = line:gsub("%s+$", "")
          break
        end
      end
    else
      item.failure = result.code == 124 and "timed out" or "failed"
    end
  end
  local ok, err = pcall(function()
    for _, item in ipairs(queue) do
      if #active == width then finish() end
      -- Start each timeout at spawn, including jobs waiting behind a slow peer.
      local spawned, job = pcall(vim.system, item.argv, { text = true, timeout = timeout })
      if spawned then
        item.job = job
        active[#active + 1] = item
      else
        item.failure = "could not start"
      end
    end
    while #active > 0 do
      finish()
    end
  end)
  if not ok then
    -- SystemObj:wait raises on CTRL-C. Stop peers before waiting for any of
    -- them, and propagate the interruption without launching queued probes.
    for _, item in ipairs(active) do
      pcall(item.job.close, item.job)
    end
    for _, item in ipairs(active) do
      pcall(item.job.wait, item.job, timeout)
    end
    error(err, 0)
  end
end

function M.new()
  local queue, by_command, paths = {}, {}, {}
  local probes = {}
  function probes.have(bin)
    if paths[bin] == nil then
      paths[bin] = vim.fn.executable(bin) == 1 and vim.fn.exepath(bin) or false
    end
    return paths[bin] ~= false
  end

  function probes.request(bin, script)
    if not probes.have(bin) then return end
    local path = paths[bin] ~= "" and paths[bin] or bin
    -- Never use the configured Python runtime to satisfy the installer's
    -- import test. Even for one interpreter the two argv sets are distinct.
    local key = (vim.uv.fs_realpath(path) or path) .. "\0" .. (script or "--version")
    if not by_command[key] then
      local item = { argv = script and { bin, "-c", script } or { bin, "--version" } }
      if bin == "node" then
        item.node = true
        item.argv[1] = path
      end
      by_command[key], queue[#queue + 1] = item, item
    end
    return by_command[key]
  end

  function probes.run()
    run(queue)
    queue = {}
  end
  return probes
end

return M
