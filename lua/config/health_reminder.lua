-- Remind interactive users to run :checkhealth config. The timestamp
-- records when the reminder appeared. Checking tools is a separate step.
local M = {}
local shown, checking = nil, false
local DAY = 24 * 60 * 60

local function read_stamp(path)
  local stat = vim.uv.fs_stat(path)
  if not stat or stat.type ~= "file" or stat.size > 64 then return nil end
  local file = io.open(path, "r")
  if not file then return nil end
  local content = file:read(64)
  file:close()
  return tonumber(content)
end

-- The source of the final rename belongs to this unique lease. Expiry
-- removes the source, so even a writer paused inside fs_rename cannot
-- replace a newer stamp. A separate ownership check would race the rename.
local function save_stamp(path, now, claim)
  local temp = claim .. "/stamp"
  local fd = vim.uv.fs_open(temp, "wx", 384)
  if not fd then return false end
  local value = tostring(now) .. "\n"
  local written = vim.uv.fs_write(fd, value, 0)
  local closed = vim.uv.fs_close(fd)
  local ok = closed and written == #value and vim.uv.fs_rename(temp, path)
  if not ok then vim.uv.fs_unlink(temp) end
  return not not ok
end

-- Concurrent first starts can both need to create the same missing parents.
local function ensure_dir(path)
  local ok, _, code = vim.uv.fs_mkdir(path, 448)
  if code == "ENOENT" then
    local parent = vim.fs.dirname(path)
    if parent and parent ~= path and ensure_dir(parent) then
      ok, _, code = vim.uv.fs_mkdir(path, 448)
    end
  end
  return ok or code == "EEXIST"
end

-- Publish a *populated* directory. Rename can never replace a nonempty
-- directory, and rmdir cannot remove one. Only the winner's marker name is
-- ever unlinked, even if cleanup resumes several acquisitions later.
local function release(dir, marker)
  vim.uv.fs_rmdir(dir .. "/" .. marker)
  vim.uv.fs_rmdir(dir)
end

local function acquire(dir)
  local function recover()
    local entries = vim.uv.fs_scandir(dir)
    if not entries then return false end
    local marker = vim.uv.fs_scandir_next(entries)
    if not marker then
      vim.uv.fs_rmdir(dir)
    elseif marker:match("^owner%-%x+$") then
      local stat = vim.uv.fs_lstat(dir .. "/" .. marker)
      if stat and stat.type == "directory" and math.abs(os.time() - stat.mtime.sec) > 60 then
        vim.uv.fs_unlink(dir .. "/" .. marker .. "/stamp")
        release(dir, marker)
      end
    end
    return true
  end

  if recover() then return nil, true end
  local id = vim.uv.random(16)
  if not id then return end
  local marker = "owner-" .. vim.text.hexencode(id)
  local staging = vim.uv.fs_mkdtemp(dir .. "-XXXXXX")
  if not staging then return end
  if vim.uv.fs_mkdir(staging .. "/" .. marker, 448) then
    if vim.uv.fs_rename(staging, dir) then return marker end
    vim.uv.fs_rmdir(staging .. "/" .. marker)
  end
  vim.uv.fs_rmdir(staging)
  return nil, recover()
end

-- Ignore invalid stamps and clock changes that put a reminder in the future.
local function recent(stamp, now, interval)
  return stamp and stamp >= 0 and stamp <= now and now - stamp < interval
end

function M.check()
  if checking or #vim.api.nvim_list_uis() == 0 then return end
  local days = vim.g.tooling_reminder_days
  if days == false or days == 0 then return end
  if type(days) ~= "number" or days <= 0 or days ~= days or days == math.huge then days = 30 end
  local now, interval = os.time(), days * DAY
  if recent(shown, now, interval) then return end
  local dir = vim.fn.stdpath("state")
  local path = dir .. "/tooling-reminder"
  local last = read_stamp(path)
  if recent(last, now, interval) then
    shown = last
    return
  end

  -- Honor a live legacy file. Expired legacy files can be left in place:
  -- old editors and new editors never delete each other's claim names.
  local legacy = vim.uv.fs_lstat(path .. ".lock")
  if legacy and legacy.type == "file" and math.abs(os.time() - legacy.mtime.sec) <= 60 then
    return
  end
  local lease = path .. ".lease"
  local marker, busy
  if ensure_dir(dir) then
    marker, busy = acquire(lease)
  end
  if busy then return end
  checking = true
  local ok, err = pcall(function()
    -- Another process may have sent the reminder while we acquired the lease.
    now = os.time()
    last = read_stamp(path)
    if recent(last, now, interval) then
      shown = last
      return
    end
    local claim = marker and lease .. "/" .. marker
    local saved = claim and save_stamp(path, now, claim)
    -- A successor owns the notification too. Preserve the warning on
    -- ordinary I/O failures while we still hold our marker.
    if claim and not saved and not vim.uv.fs_lstat(claim) then return end
    shown = now
    local message = "Tooling health review due: run :checkhealth config to review missing tools, "
      .. "skipped integrations, and version warnings."
    if not saved then
      message = message .. " Reminder timing could not be saved to " .. dir .. "."
    end
    vim.notify(message, vim.log.levels.INFO, { title = "Tooling health reminder" })
  end)
  if marker then release(lease, marker) end
  checking = false
  if not ok then error(err) end
end

function M.setup()
  vim.api.nvim_create_autocmd({ "VimEnter", "FocusGained" }, {
    group = require("config.util").augroup("tooling_reminder"),
    callback = function()
      vim.schedule(M.check)
    end,
    desc = "Periodic reminder to review optional tool health",
  })
  if vim.v.vim_did_enter == 1 then vim.schedule(M.check) end
end

return M
