---@class ManagerInstall
---@field dir string
---@field url string
---@field lockfile string
---@field git fun(argv:string[]):string,boolean
---@field installed fun(dir:string):boolean

-- Only first installs and migrations reach this file. Lazy cannot restore
-- itself yet, so check the lock before running any code from the clone.
local function locked_commit(lockfile)
  -- stat alone reports ENOENT for both a missing lock and a broken link.
  -- Only the first case permits installing the tip of the manager branch.
  local stat, err, code = vim.uv.fs_lstat(lockfile)
  if not stat then
    if code == "ENOENT" then return nil end -- A checkout without a lock follows main.
    return nil, "Cannot inspect plugin lockfile: " .. tostring(err)
  end
  if stat.type == "link" then
    stat, err = vim.uv.fs_stat(lockfile)
    if not stat then return nil, "Cannot resolve plugin lockfile: " .. tostring(err) end
  end
  if stat.type ~= "file" then return nil, "Expected a regular plugin lockfile: " .. lockfile end
  local ok, lock = pcall(function()
    -- Text-mode readfile turns NUL into valid JSON whitespace.
    local text = vim.fn.readfile(lockfile, "B"):gsub("^\239\187\191", "")
    assert(not text:find("\0", 1, true))
    return vim.json.decode(text)
  end)
  if not ok or type(lock) ~= "table" then
    return nil, "Cannot read a valid plugin lockfile: " .. lockfile
  end
  local manager = lock["lazy.nvim"]
  local commit = type(manager) == "table" and manager.commit or nil
  if type(commit) ~= "string" or #commit ~= 40 or not commit:match("^%x+$") then
    return nil, "Missing or invalid lazy.nvim commit in " .. lockfile
  end
  return commit
end

-- A migration owns an existing checkout and supplies its own guarded
-- publish function. Only a fresh install can reuse another editor's winner.
---@param manager ManagerInstall
local function stage(manager, staging, commit, publish)
  local out, ok = manager.git({
    "git",
    "clone",
    "--filter=blob:none",
    "--origin=origin",
    "--branch=main",
    manager.url,
    staging,
  })
  if not ok then
    if not publish and manager.installed(manager.dir) then return true end
    return false, "git clone " .. manager.url .. " failed:\n" .. out
  end
  if commit then
    out, ok = manager.git({ "git", "-C", staging, "checkout", "--detach", commit })
    if not ok then
      return false, "Cannot check out locked lazy.nvim commit " .. commit .. ":\n" .. out
    end
  end
  if not manager.installed(staging) then
    return false, "The cloned lazy.nvim checkout is incomplete"
  end
  if publish then return publish(staging) end

  -- Check both sides of the rename. A competing editor may finish after
  -- our existence check. Leave an incomplete destination alone for recovery.
  local moved, err
  if not vim.uv.fs_lstat(manager.dir) then
    moved, err = vim.uv.fs_rename(staging, manager.dir)
  end
  if moved or manager.installed(manager.dir) then return true end
  return false, "Cannot publish lazy.nvim checkout: " .. (err or "destination already exists")
end

---@param manager ManagerInstall
---@param publish? fun(staging:string):boolean?,string?
---@return boolean, string?
return function(manager, publish)
  if vim.fn.executable("git") == 0 then
    return false, "git is not on PATH. Install Git to download lazy.nvim."
  end
  local commit, err = locked_commit(manager.lockfile)
  if err then return false, err end

  -- This process owns only this sibling. Use one cleanup path for failed
  -- clones, failed checkouts, races and unexpected errors in the publisher.
  local staging = manager.dir .. ".tmp-" .. vim.fn.getpid() .. "-" .. vim.uv.hrtime()
  local ok, installed, reason = pcall(stage, manager, staging, commit, publish)
  vim.fn.delete(staging, "rf")
  if not ok then return false, tostring(installed) end
  return installed, reason
end
