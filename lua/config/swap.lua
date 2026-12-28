-- Read swap headers for recovery, :SwapClean and :DiagnosticDump.
-- Keep discovery read-only. config.swap_commands handles confirmation
-- and rechecks files before removal.
local Util = require("config.util")
local M = {}

-- An editor can rewrite a swap in place while a confirmation is open.
-- Compare both identity and metadata to detect this case.
M.same_swap_file = Util.same_file_version

-- Neovim records up to 39 hostname bytes in a swap header and compares
-- them case-insensitively. Only check a PID on the matching host. A shared
-- directory can contain swaps from editors running on another machine.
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
-- Resolve each configured swap directory once. Util.option_paths handles
-- escaped commas while preserving Windows path separators.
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
      dir = file and Util.join_relative(vim.fs.dirname(file), dir)
    elseif dir == "" then
      dir = vim.fn.getcwd()
    end
    if dir then dir = Util.literal_path(dir, true) end
    if dir then
      -- A UNC share is absolute even without its trailing slash. Keep
      -- the inventory's existing spelling and preserve drive roots.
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
  p = Util.literal_path(expand_home(p or ""))
  if not p then return nil end
  if vim.fn.has("win32") == 1 then p = p:lower() end
  return p
end

-- A process can have several active swaps. A checkpoint for a different
-- file in this same editor cannot protect the draft we're checking.
function M.owns_swap(info, path)
  if info.error or info.pid ~= vim.fn.getpid() or not M.local_swap_host(info) then return false end
  local source = info.fname and norm(info.fname)
  return source ~= nil and source == norm(path)
end

-- Both recovery lookup and inventory must recognize the same filenames.
-- The caller decides how to handle unreadable headers and relative dirs.
-- Destructive commands request snapshots. Take metadata before reading the
-- header so a replacement during discovery cannot become the approved file.
-- Reports and large-file collision checks need only the headers.
local function each_swap(dirs, visit, interrupted, snapshots)
  -- A missing or unreadable directory must not stop the rest of the scan.
  for _, dir in ipairs(dirs) do
    local prefix = dir:gsub("/$", "") .. "/"
    local handle = vim.uv.fs_scandir(dir)
    while handle do
      local name, t = vim.uv.fs_scandir_next(handle)
      if not name then break end
      -- A cleaner may still be running. Never descend into its workspace
      -- or decide that an old one is safe to remove based on its age.
      if interrupted and t == "directory" and name:match("^%.nvim%-swap%-%x+$") then
        interrupted[#interrupted + 1] = prefix .. name
      elseif t == "file" and name:match("%.sw[a-z]$") then
        local swap = prefix .. name
        local stat = snapshots and vim.uv.fs_lstat(swap)
        local ok, info = pcall(vim.fn.swapinfo, swap)
        info = ok and type(info) == "table" and info or { error = "unreadable" }
        if snapshots then snapshots[swap] = { stat = stat, header = info } end
        visit(swap, info)
      end
    end
  end
end

-- Match the source path recorded in each readable swap header.
function M.swaps_for(path, snapshots)
  local want, found = norm(path), {}
  if not want then return found end
  each_swap(swap_dirs(path), function(swap, info)
    if not info.error and info.fname and norm(info.fname) == want then found[#found + 1] = swap end
  end, nil, snapshots)
  return found
end

-- Return swap records, directories searched and active or interrupted
-- cleanup directories. Check ownership before treating a file as clean
-- or dirty. A remote or unknown host means
-- we cannot establish whether its editor is still running. For unreadable
-- headers, only a zero-byte file over a minute old qualifies as empty.
function M.inventory(snapshots)
  local dirs, interrupted = swap_dirs(), {}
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
  end, interrupted, snapshots)
  return list, dirs, interrupted
end

return M
