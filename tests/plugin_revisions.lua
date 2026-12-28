-- Check the source lock, never Lazy's writable copy. Run once in the parent
-- before loading cached plugins. Git resolves packed refs and linked worktrees.
return function(lockfile, root)
  local tests = vim.fs.dirname(debug.getinfo(1, "S").source:sub(2))
  local env = dofile(tests .. "/fixtures/editor_environment.lua")(vim.fn.environ())
  -- A local cache check must never fetch objects from a promisor remote.
  env.GIT_NO_LAZY_FETCH = "1"
  local text = vim.fn.readfile(lockfile, "B"):gsub("^\239\187\191", "")
  local decoded, lock = pcall(vim.json.decode, text)
  local errors, missing, pending = {}, false, {}

  -- Validate the entire inventory before using a name as a path or starting
  -- any jobs. A missing commit must never compare equal to a failed Git read.
  if not decoded or text:find("\0", 1, true) or type(lock) ~= "table" or not next(lock) then
    error("empty or invalid plugin pins in " .. lockfile)
  end
  for name, pin in pairs(lock) do
    local commit = type(pin) == "table" and pin.commit
    if
      type(name) ~= "string"
      or name == ""
      or name == "."
      or name == ".."
      or name:find("[/\\:%z]")
      or type(commit) ~= "string"
      or #commit ~= 40
      or not commit:match("^%x+$")
    then
      errors[#errors + 1] = "invalid plugin pin: " .. tostring(name)
    end
  end
  if #errors > 0 then
    table.sort(errors)
    error(lockfile .. ": " .. table.concat(errors, "\n"))
  end

  local function compare(name, actual)
    local expected = lock[name].commit:lower()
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
    -- Porcelain v2 reports HEAD and both index and worktree changes in
    -- one process. Build outputs that Git does not track are expected.
    local status = result.code == 0 and (result.signal or 0) == 0 and result.stdout or ""
    local revision = status:match("^# branch%.oid (%S+)")
    compare(entry.name, revision)
    if revision and status:find("\n[12u] ") then
      errors[#errors + 1] = entry.name .. ": tracked changes in test cache"
    end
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
      local ok, job = pcall(vim.system, {
        "git",
        "-C",
        path,
        "--no-optional-locks",
        "status",
        "--porcelain=v2",
        "--branch",
        "--no-ahead-behind",
        "--untracked-files=no",
      }, { text = true, clear_env = true, env = env })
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
