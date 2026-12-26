-- Only run before loading any Lazy modules. Normal launches of the maintained
-- manager and offline profiles need neither a Git executable nor a network.
local uv = vim.uv
local previous = {
  ["306a05526ada86a7b30af95c5cc81ffba93fef97"] = true,
  ["bd97f99410c0297f142a22fed82620876ac78a49"] = true,
}

local function directory(path)
  local entry = uv.fs_lstat(path)
  return entry and entry.type == "directory"
end

local function recognized(path, git)
  -- Reject linked worktrees, custom branches, alternate remotes and edits,
  -- including ignored build products. Keep the entire old clone for rollback.
  if package.loaded.lazy or package.loaded["lazy.core.config"] then return end
  if
    not directory(vim.fs.dirname(path))
    or not directory(path)
    or not directory(path .. "/.git")
  then
    return
  end
  if uv.fs_lstat(path .. "/.git/worktrees") then return end
  local function read(...)
    local out, ok = git({ "git", "--no-optional-locks", "-C", path, ... })
    return ok and vim.trim(out) or nil
  end
  local origin = read("config", "--local", "--get-all", "remote.origin.url")
  if origin ~= "https://github.com/folke/lazy.nvim.git" or read("remote") ~= "origin" then
    return
  end
  local head = read("rev-parse", "HEAD")
  if not previous[head] or read("rev-parse", "--abbrev-ref", "HEAD") ~= "HEAD" then return end
  local status = read("status", "--porcelain", "--untracked-files=all", "--ignored=matching")
  -- A normal installation generates this ignored help index. Preserve it
  -- with the old checkout. Other extra files require manual review.
  if status == "!! doc/tags" then
    local tags = uv.fs_lstat(path .. "/doc/tags")
    if not tags or tags.type ~= "file" then return end
  elseif status ~= "" then
    return
  end
  return head
end

return function(path, guard, git, clone)
  local acquired, err = uv.fs_mkdir(guard, 448)
  if not acquired then return false, tostring(err) end
  local ok, failure = pcall(function()
    local old = assert(recognized(path, git), "Inspect the existing manager before migrating")
    local backup = vim.fn.stdpath("data") .. "/lazy-upstream-" .. old:sub(1, 8)
    assert(not uv.fs_lstat(backup), "A previous backup exists at " .. backup)
    local function publish(staging)
      -- The download may take minutes. Recheck ownership under the guard.
      if recognized(path, git) ~= old or uv.fs_lstat(backup) then
        return nil, "The checkout changed during migration"
      end
      local saved, save_error = uv.fs_rename(path, backup)
      if not saved then return nil, save_error end
      local installed, install_error = uv.fs_rename(staging, path)
      if not installed then
        if not uv.fs_lstat(path) then uv.fs_rename(backup, path) end
        return nil, install_error .. " (original checkout or backup at " .. backup .. ")"
      end
      return true
    end
    -- Propagate the original failure through the guard. The caller reports
    -- it once, after this editor has released the migration lock.
    local installed, reason = clone(publish)
    if not installed then error(reason, 0) end
  end)
  uv.fs_rmdir(guard)
  return ok, failure
end
