-- Read-only swap discovery. Never prompt, register handlers, or unlink files
-- here. Commands must check file identity and ownership again after prompting.
local Util = require("config.util")
local M = {}

-- A confirmation can stay open while another editor creates, replaces or
-- updates a swap. Compare both identity and contents' metadata afterward;
-- checking only the inode misses an in-place update of recovery data.
function M.same_swap_file(before, after)
  return before
    and after
    and before.type == "file"
    and after.type == "file"
    and before.dev == after.dev
    and before.ino == after.ino
    and before.size == after.size
    and before.mtime.sec == after.mtime.sec
    and before.mtime.nsec == after.mtime.nsec
end

-- Neovim stores at most 39 hostname bytes in the swap header and compares
-- them case-insensitively. A PID is meaningful only on that same host;
-- a shared state directory may contain a swap from a running remote editor.
function M.local_swap_host(info)
  return type(info.host) == "string"
    and info.host ~= ""
    and info.host:lower() == vim.fn.hostname():sub(1, 39):lower()
end

function M.swap_host(info)
  return type(info.host) == "string" and info.host ~= "" and info.host or "unknown host"
end

function M.live_owner(info)
  if not M.local_swap_host(info) then return nil end
  local pid = type(info.pid) == "number" and info.pid or 0
  if pid <= 0 then return nil end
  -- Only ESRCH establishes that a recorded process no longer exists.
  local _, _, code = vim.uv.kill(pid, 0)
  return code ~= "ESRCH" and pid or nil
end
-- Decode the stored 'directory' option like Neovim's copy_option_part().
-- Only a backslash immediately before a comma is removed; other
-- backslashes (including Windows/UNC separators) are literal. Even two
-- backslashes before a comma still quote that comma, retaining one slash.
-- :set's own escaping has already happened before we read vim.o.directory.
local function swap_dirs(file)
  local dirs, seen = {}, {}
  for _, dir in ipairs(Util.option_paths(vim.o.directory)) do
    -- "." and "./sub" are relative to the edited file. An inventory
    -- without a buffer cannot resolve these entries.
    if
      dir == "."
      or dir:sub(1, 2) == "./"
      or (vim.fn.has("win32") == 1 and dir:sub(1, 2) == ".\\")
    then
      -- Both option values and resolved filenames are already expanded by Neovim.
      dir = file
        and vim.fs.normalize(
          Util.join_relative(vim.fs.dirname(file), vim.fs.normalize(dir, { plain = true })),
          { plain = true }
        )
    elseif dir == "" then
      dir = vim.fs.normalize(vim.fn.getcwd(), { plain = true })
    else
      dir = vim.fs.normalize(dir, { plain = true })
    end
    if dir then
      -- Keep the existing share spelling in inventory output. Unlike a
      -- drive root, a UNC share is still absolute without a final slash.
      if
        vim.fn.has("win32") == 1
        and dir:match("^//[^/]+/[^/]+/$")
        and not dir:match("^//[?.]/")
      then
        dir = dir:sub(1, -2)
      end
      local key = vim.fn.has("win32") == 1 and dir:lower() or dir
      if not seen[key] then
        dirs[#dirs + 1], seen[key] = dir, true
      end
    end
  end
  return dirs
end

-- Swap files record a path under your home folder as `~user/…`
-- (:h usr_11.txt). Match the current user explicitly and use $HOME as
-- Neovim does when abbreviating. Libuv prefers USERPROFILE on Windows.
local function expand_home(p)
  -- Absolute filenames dominate full scans. Only ~user needs an account lookup.
  if p:sub(1, 1) ~= "~" then return p end
  local rest = p:match("^~([/\\].*)$")
  if not rest then
    local account = vim.uv.os_get_passwd()
    if not account or not account.username then return p end
    rest = p:match("^~" .. vim.pesc(account.username) .. "([/\\].*)$")
  end
  local home = rest and (vim.env.HOME or vim.uv.os_homedir())
  return home and (home .. rest) or p
end

local function norm(p)
  p = vim.fs.normalize(expand_home(p or ""), { plain = true })
  if vim.fn.has("win32") == 1 then p = p:lower() end
  return p
end

-- Both recovery lookup and inventory must recognize the same filenames.
-- The caller decides how to handle unreadable headers and relative dirs.
local function each_swap(dirs, visit)
  -- A missing or unreadable dir is skipped: there is nothing to list.
  for _, dir in ipairs(dirs) do
    local prefix = dir:gsub("/$", "") .. "/"
    local handle = vim.uv.fs_scandir(dir)
    while handle do
      local name, t = vim.uv.fs_scandir_next(handle)
      if not name then break end
      if t == "file" and name:match("%.sw[a-z]$") then
        local swap = prefix .. name
        local ok, info = pcall(vim.fn.swapinfo, swap)
        info = ok and type(info) == "table" and info or { error = "unreadable" }
        visit(swap, info)
      end
    end
  end
end

-- Every swap in the 'directory' dirs whose recorded fname is this path.
function M.swaps_for(path)
  local want, found = norm(path), {}
  each_swap(swap_dirs(path), function(swap, info)
    if not info.error and info.fname and norm(info.fname) == want then found[#found + 1] = swap end
  end)
  return found
end

-- Every swap in the scannable 'directory' dirs, classified:
--   { swap, fname, pid, kind, error }, kind one of
--   own · live (another running local Nvim) · remote (unknown host owner)
--   · empty (unreadable, 0 bytes, over a
--   minute old) · unreadable · dirty (unsaved changes) · clean.
-- Returns the list and the dirs scanned. Also used by :DiagnosticDump.
function M.inventory()
  local dirs = swap_dirs()
  local mypid, now, list = vim.fn.getpid(), os.time(), {}
  each_swap(dirs, function(swap, info)
    local pid = type(info.pid) == "number" and info.pid or 0
    local kind
    if not info.error and not M.local_swap_host(info) then
      kind = "remote"
    elseif pid > 0 and pid == mypid then
      kind = "own"
    elseif M.live_owner(info) then
      kind = "live"
    elseif info.error then
      local st = vim.uv.fs_stat(swap)
      kind = (st and st.size == 0 and now - st.mtime.sec > 60) and "empty" or "unreadable"
    else
      kind = info.dirty == 1 and "dirty" or "clean"
    end
    list[#list + 1] = {
      swap = swap,
      fname = info.fname,
      pid = pid,
      host = info.host,
      kind = kind,
      error = info.error,
    }
  end)
  return list, dirs
end

return M
