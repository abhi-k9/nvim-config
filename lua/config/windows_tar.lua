-- Keep the Windows executable selection and health check on the same
-- rules. Only prepare() may copy files or change PATH.
local M = {}

local function same(a, b)
  return vim.fs.normalize(a, { plain = true }):lower()
    == vim.fs.normalize(b, { plain = true }):lower()
end

local function paths(opts)
  local system = opts.system_tar or ((vim.env.SystemRoot or "C:\\Windows") .. "\\System32\\tar.exe")
  local dir = opts.dir or (vim.fn.stdpath("data") .. "/tar-shim")
  return system, dir, dir .. "/tar.exe"
end

-- The whole directory gets PATH priority. Reject redirects, PATH separators
-- and unrelated programs, allowing temporary copies from overlapping starts.
local function dedicated(dir)
  if dir:find(";", 1, true) then return false end
  local stat, _, code = vim.uv.fs_lstat(dir)
  if not stat then return code == "ENOENT" end
  if stat.type ~= "directory" then return false end
  local scan = vim.uv.fs_scandir(dir)
  if not scan then return false end
  while true do
    local file = vim.uv.fs_scandir_next(scan)
    if not file then return true end
    if file:lower() ~= "tar.exe" and not file:match("^tar%.exe%.tmp%-%d+%-%d+$") then
      return false
    end
  end
end

-- File metadata alone cannot establish that a cached executable is still
-- the system copy. Compare in bounded chunks before adding its directory to PATH.
local function same_contents(source, cached, size)
  local a = vim.uv.fs_open(source, "r", 0)
  if not a then return false end
  local b = vim.uv.fs_open(cached, "r", 0)
  if not b then
    vim.uv.fs_close(a)
    return false
  end
  local equal = true
  for offset = 0, size - 1, 65536 do
    local length = math.min(65536, size - offset)
    local block = vim.uv.fs_read(a, length, offset)
    if not block or #block ~= length or block ~= vim.uv.fs_read(b, length, offset) then
      equal = false
      break
    end
  end
  vim.uv.fs_close(a)
  vim.uv.fs_close(b)
  return equal
end

local function verified(src, system, dst, shim)
  return dst ~= nil
    and dst.type == "file"
    and dst.size == src.size
    and dst.mtime.sec == src.mtime.sec
    and same_contents(system, shim, src.size)
end

function M.is_system_tar(path, opts)
  if path == "" then return false end
  local system, dir, shim = paths(opts or {})
  if same(path, system) then return true end
  local src = vim.uv.fs_stat(system)
  return src ~= nil
    and src.type == "file"
    and src.size > 0
    and same(path, shim)
    and dedicated(dir)
    and verified(src, system, vim.uv.fs_lstat(shim), shim)
end

-- Mason extracts archives with tar. Some Windows installations find a
-- different tar first on PATH. It may reject --no-same-owner or interpret
-- the drive letter in a Windows path as a remote host.
--
-- Put a copy of System32's tar.exe in its own directory so other commands
-- such as find and sort keep their usual meaning. Only this editor and its
-- children inherit the change. Set vim.g.windows_tar_shim = false to opt out.
-- Tests can supply is_win, system_tar and dir via o. Return the directory
-- added to PATH, or nil when no change was needed.
function M.prepare(o)
  o = o or {}
  local is_win = o.is_win
  if is_win == nil then is_win = vim.fn.has("win32") == 1 end
  if not is_win or vim.g.windows_tar_shim == false then return nil end
  local system_tar, dir, shim = paths(o)
  local src = vim.uv.fs_stat(system_tar)
  if not src or src.type ~= "file" or src.size == 0 then return nil end
  local current = vim.fn.exepath("tar")
  if current ~= "" and same(current, system_tar) then return nil end
  if not dedicated(dir) then
    vim.notify("tar shim needs a dedicated directory. Check " .. dir, vim.log.levels.WARN)
    return nil
  end
  local dst = vim.uv.fs_lstat(shim)
  if not verified(src, system_tar, dst, shim) then
    vim.fn.mkdir(dir, "p")
    -- Simultaneous editor starts must not rename or unlink each other's copy.
    local tmp = shim .. ".tmp-" .. vim.fn.getpid() .. "-" .. ("%.0f"):format(vim.uv.hrtime())
    local ok, err = vim.uv.fs_copyfile(system_tar, tmp, { excl = true })
    local copied = ok
    if ok then
      ok, err = vim.uv.fs_utime(tmp, src.atime.sec, src.mtime.sec)
    end
    if ok then
      if dst and dst.type ~= "file" then vim.uv.fs_unlink(shim) end
      ok, err = vim.uv.fs_rename(tmp, shim)
    end
    if not ok then
      if copied then vim.uv.fs_unlink(tmp) end
      vim.notify(
        "tar shim: could not copy " .. system_tar .. ": " .. tostring(err),
        vim.log.levels.WARN
      )
      return nil
    end
  end
  local prefix = dir .. ";"
  if not vim.startswith(vim.env.PATH or "", prefix) then
    vim.env.PATH = prefix .. (vim.env.PATH or "")
  end
  return dir
end

return M
