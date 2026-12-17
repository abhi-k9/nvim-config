-- Removal needs a stronger primitive than libuv's pathname-only unlink.
-- Keep native calls here, off the startup path. Never fall back to unlink
-- or an ordinary rename when a platform or filesystem lacks the primitive.
local uv = vim.uv
local same = require("config.swap").same_swap_file
local M = {}

-- Linux renameat2(AT_FDCWD, ..., RENAME_EXCHANGE) and Darwin
-- renamex_np(..., RENAME_SWAP) can exchange a file and a directory.
local function native_exchange(ffi)
  if ffi.os == "Linux" then
    ffi.cdef("int renameat2(int, const char *, int, const char *, unsigned int);")
    local rename = ffi.C.renameat2
    return function(a, b)
      return rename(-100, a, -100, b, 2)
    end
  elseif ffi.os == "OSX" then
    ffi.cdef("int renamex_np(const char *, const char *, unsigned int);")
    local rename = ffi.C.renamex_np
    return function(a, b)
      return rename(a, b, 2)
    end
  end
end

local function matches(path, before, header)
  if not same(before, uv.fs_lstat(path)) then return false end
  local ok, info = pcall(vim.fn.swapinfo, path)
  return ok and vim.deep_equal(info, header) and same(before, uv.fs_lstat(path))
end

-- The open handle denies write and delete sharing. Validate while that
-- exclusion holds, then set FileDispositionInfo on this exact handle.
-- Closing the handle (including on process exit) releases the exclusion.
local function windows(ffi)
  ffi.cdef([[
    int __stdcall MultiByteToWideChar(unsigned int, unsigned long, const char *, int, uint16_t *, int);
    void * __stdcall CreateFileW(const uint16_t *, unsigned long, unsigned long, void *, unsigned long, unsigned long, void *);
    int __stdcall SetFileInformationByHandle(void *, int, void *, unsigned long);
    int __stdcall CloseHandle(void *);
    unsigned long __stdcall GetLastError(void);
  ]])
  local win = ffi.C
  local function failure()
    return "Windows error "
      .. tonumber(win.GetLastError())
      .. "; close the owner and check permissions"
  end
  return function(path, before, header)
    local name = path:gsub("/", "\\")
    local wide = ffi.new("uint16_t[?]", #name + 1)
    if win.MultiByteToWideChar(65001, 8, name, -1, wide, #name + 1) == 0 then
      return nil, failure()
    end
    -- DELETE, FILE_SHARE_READ, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT.
    local handle = win.CreateFileW(wide, 0x10000, 1, nil, 3, 0x200000, nil)
    if handle == ffi.cast("void *", -1) then return nil, failure() end
    local ok, err = false, "changed or in use; not deleted"
    if matches(path, before, header) then
      local delete = ffi.new("int[1]", 1)
      ok = win.SetFileInformationByHandle(handle, 4, delete, ffi.sizeof(delete)) ~= 0
      if not ok then err = failure() end
    end
    win.CloseHandle(handle)
    return ok, err
  end
end

local function setup()
  local ffi = require("ffi")
  if ffi.os == "Windows" then
    M.delete_windows = windows(ffi)
  else
    local exchange = assert(native_exchange(ffi))
    M.exchange = function(path, held)
      if exchange(path, held) == 0 then return true end
      return nil, "atomic exchange failed (errno " .. ffi.errno() .. ")"
    end
  end
end
local supported = pcall(setup)

-- While the swap is in the private directory, an empty directory occupies
-- its public name. An ordinary rename would leave a gap for a new editor.
-- A displaced writer can later unlink that new editor's swap on exit.
local function acquire(path, held, before, header)
  local ok, err = uv.fs_mkdir(held, 448)
  if not ok then return nil, err end
  local gate = uv.fs_lstat(held)
  if gate then
    ok, err = M.exchange(path, held)
  end
  if not gate or not ok then
    uv.fs_rmdir(held)
    return nil, err or "cannot inspect swap guard"
  end

  local function guarded()
    local public = uv.fs_lstat(path)
    return public
      and public.type == "directory"
      and public.dev == gate.dev
      and public.ino == gate.ino
  end
  if matches(held, before, header) and guarded() then
    -- rmdir cannot remove a regular swap. Once the guard is gone, only
    -- the exclusively held entry is ever unlinked, even on failure.
    ok, err = uv.fs_rmdir(path)
    if ok then return uv.fs_unlink(held) end
  else
    err = "changed during cleanup; not deleted"
  end
  if not guarded() then return nil, "swap guard changed" end
  local restored, reason = M.exchange(path, held)
  if not restored then return nil, err .. "; restore failed: " .. reason end
  uv.fs_rmdir(held)
  return nil, err
end

function M.remove(path, before, header)
  if not supported or not before.ino or before.ino == 0 then
    return nil, "safe swap deletion unavailable; not deleted"
  end
  if M.delete_windows then return M.delete_windows(path, before, header) end

  -- Pin the inode through the exchange so its number cannot be recycled.
  local fd, err = uv.fs_open(path, uv.constants.O_NONBLOCK, 0)
  if not fd then return nil, err end
  if not same(before, uv.fs_fstat(fd)) then
    uv.fs_close(fd)
    return nil, "changed since confirmation; not deleted"
  end
  local name = vim.fs.basename(path)
  local dir = require("config.util").join_relative(
    vim.fs.dirname(path),
    ".nvim-swap-" .. vim.fn.sha256(name):sub(1, 16)
  )
  -- One cleaner per name. Never adopt another process's directory, even
  -- if it looks abandoned. Keep the suffix so nvim -r can read it directly.
  local ok
  ok, err = uv.fs_mkdir(dir, 448)
  if ok then
    local held = dir .. "/" .. name
    ok, err = acquire(path, held, before, header)
    if not uv.fs_rmdir(dir) then
      err = (err or "cleanup interrupted") .. "\nCheck for recovery data at " .. held
      ok = false
    end
  end
  uv.fs_close(fd)
  return ok, err
end

return M
