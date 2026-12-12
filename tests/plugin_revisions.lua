-- Check the source lock, never Lazy's writable copy. Run once in the parent
-- before loading cached plugins. Git resolves packed refs and linked worktrees.
return function(lockfile, root)
  local lock = vim.json.decode(table.concat(vim.fn.readfile(lockfile), "\n"))
  local errors, missing, pending = {}, false, {}

  local function compare(name, actual)
    local expected = lock[name].commit
    if actual ~= expected then
      errors[#errors + 1] = ("%s: expected %s, found %s"):format(
        name,
        expected,
        actual or "invalid checkout"
      )
    end
  end

  -- Overlap independent local Git processes without launching the entire
  -- lockfile at once. Drain every job before the test harness starts.
  local function finish()
    local entry = table.remove(pending, 1)
    local result = entry.job:wait(5000)
    compare(entry.name, result.code == 0 and vim.trim(result.stdout) or nil)
  end
  for name in pairs(lock) do
    local path = root .. "/" .. name
    if not vim.uv.fs_lstat(path) then
      missing = true
    elseif not vim.uv.fs_lstat(path .. "/.git") then
      -- Without a .git marker Git could report the parent checkout's HEAD.
      compare(name)
    else
      if #pending == 4 then finish() end
      local ok, job = pcall(vim.system, { "git", "-C", path, "rev-parse", "HEAD" }, { text = true })
      if ok then
        pending[#pending + 1] = { name = name, job = job }
      else
        compare(name)
      end
    end
  end
  while #pending > 0 do
    finish()
  end
  table.sort(errors)
  return errors, missing
end
