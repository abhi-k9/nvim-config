-- Each test owns a fresh directory and a single publisher per signal. Close
-- the sibling before renaming it so readers never open an in-progress file
-- (or hold it open across a replacement on Windows).
local M = {}

function M.publish(path, line)
  assert(type(line) == "string" and line ~= "", "empty signal: " .. path)
  local pending = path .. ".tmp"
  local ok, err = pcall(function()
    assert(vim.fn.writefile({ line }, pending) == 0, "cannot write " .. pending)
    assert(vim.uv.fs_rename(pending, path))
  end)
  if not ok then
    vim.uv.fs_unlink(pending)
    error(err)
  end
end

-- A paused writer must still be alive when the parent takes over.
function M.await(job, path, timeout)
  local ready = vim.wait(timeout, function()
    return job:is_closing() or vim.fn.filereadable(path) == 1
  end, 10)
  if job:is_closing() then
    local result = job:wait(5000)
    error(
      ("writer exited before %s (code %d, signal %d)\n%s%s"):format(
        path,
        result.code,
        result.signal,
        result.stdout or "",
        result.stderr or ""
      )
    )
  end
  assert(ready, "timed out waiting for " .. path)
  local lines = vim.fn.readfile(path)
  assert(#lines == 1 and lines[1] ~= "", "invalid signal: " .. path)
  return lines[1]
end

return M
