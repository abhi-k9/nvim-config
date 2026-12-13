-- Neovim's session script format and filesystem boundary. Keep backend
-- naming, callbacks and optional companion contents in session_store.
local M = {}
local uv = vim.uv
local lib = require("auto-session.lib")
local util = require("config.util")

local function stat(path)
  local info, err, code = uv.fs_lstat(path)
  if not info and code ~= "ENOENT" then error(err) end
  return info
end

-- Read at most a short header and 1 KiB of footer, even for large layouts.
-- readfile(path, "", -4) still scans every line. Accept LF and CRLF.
local function inspect(path, header_only)
  local flags = bit.bor(uv.constants.O_RDONLY, uv.constants.O_NONBLOCK or 0)
  local fd = assert(uv.fs_open(path, flags, 0))
  local ok, native, complete = pcall(function()
    local info = assert(uv.fs_fstat(fd))
    assert(info.type == "file", "Expected a regular session file: " .. path)
    local header = assert(uv.fs_read(fd, 64, 0))
    if header == "" then return false, false end
    local first = header:match("^[^\r\n]*")
    -- Preserve the backend's broader SessionLoad marker when deciding
    -- whether an adjacent file could be someone else's layout.
    if header_only then return first:find("SessionLoad", 1, true) ~= nil end
    -- A torn first line can be valid Vimscript (even a bare :let). Reject
    -- exact, unterminated prefixes before allowing custom session scripts.
    if info.size == #first and ("let SessionLoad = 1"):sub(1, #first) == first then
      return true, false
    end
    -- Hand-written sessions may have no native footer.
    if not first:match("^let%s+SessionLoad%s*=%s*1%s*$") then return false, true end
    local tail = assert(uv.fs_read(fd, 1024, math.max(0, info.size - 1024)))
    return true, tail:find("\nunlet SessionLoad\r?\n") ~= nil
  end)
  uv.fs_close(fd)
  if not ok then error(native) end
  return native, complete
end

local function validate(path, staged)
  local native, complete = inspect(path)
  if not complete or (staged and not native) then
    error((native and "Incomplete" or "Empty or invalid") .. " session file: " .. path)
  end
end

local function extra_file(stem)
  local path = stem .. "x.vim"
  local info = stat(path)
  return path, info, info and (info.type ~= "file" or inspect(path, true))
end

local function extra_name(stem)
  local suffix = stem:sub(-1)
  return suffix == "x" or (suffix == "X" and vim.o.fileignorecase)
end

-- :mksession scripts automatically source <stem>x.vim. A second session
-- at that path would replace the first layout during restore. Check both
-- naming directions, including sessions created before this guard.
function M.companion(path)
  local stem = assert(path:match("^(.*)%.vim$"), "Expected a .vim session: " .. path)
  local function conflict(other)
    error(
      "Session name conflicts with " .. other .. ". Back up both files and use a different name."
    )
  end
  if extra_name(stem) then
    local parent = stem:sub(1, -2) .. ".vim"
    if lib.is_session_file(parent) then conflict(parent) end
    if stat(path) and not lib.is_native_session(path) then conflict(path) end
  end
  local extra, info, reserved = extra_file(stem)
  if reserved then conflict(extra) end
  return extra, info
end

-- Serialize only the final filesystem operations. Never hold a lock over
-- SessionWritePre, arbitrary post-write hooks, or an interactive picker.
-- Adjacent x.vim names share a lock because they can name the same file.
local function locked(path, fn)
  local stem = vim.fs.basename(path):lower():gsub("x*%.vim$", "")
  local lock =
    vim.fs.joinpath(vim.fs.dirname(path), ".save-" .. vim.fn.sha256(stem):sub(1, 16) .. ".lock")
  for attempt = 1, 100 do
    local acquired, err, code = uv.fs_mkdir(lock, 448)
    if acquired then
      local ok, result = pcall(fn)
      local released, failure = uv.fs_rmdir(lock)
      if not released then vim.notify(failure, vim.log.levels.WARN) end
      if not ok then error(result) end
      return result
    end
    if code ~= "EEXIST" or attempt == 100 then error(err) end
    uv.sleep(5)
  end
end

-- A copy must never inherit a review from an earlier layout of this name.
function M.copy(path, original, source, name)
  return locked(path, function()
    assert(not stat(path .. ".diffview.json"), "Existing review for " .. path)
    return original(source, name)
  end)
end

-- A post-write hook can pause while another editor replaces or deletes
-- this layout. The staged file's identity follows it through rename.
function M.if_current(path, version, fn)
  return locked(path, function()
    if util.same_file_version(version, stat(path)) then return fn() end
  end)
end

-- A hook can edit a file in place and restore its mtime. For deletion
-- both snapshots refer to the same path, so also compare ctime. Publication
-- checks use the pre-rename identity instead, where ctime can change.
local function unchanged(path, expected)
  local current = stat(path)
  return util.same_file_version(expected, current)
    and expected.ctime.sec == current.ctime.sec
    and expected.ctime.nsec == current.ctime.nsec
end

local function remove(path, expected)
  if unchanged(path, expected) then assert(uv.fs_unlink(path)) end
end

-- An adjacent x.vim can itself be a session. It blocks writes to this
-- name, but deleting the main script must leave that other layout alone.
function M.delete(path, before_delete)
  local version = stat(path)
  local stem = assert(path:match("^(.*)%.vim$"), "Expected a .vim session: " .. path)
  -- Explicit deletion can bypass discovery. The parent may already be gone.
  if not version or version.type ~= "file" then return false end
  if extra_name(stem) and not lib.is_native_session(path) then return false end
  -- A hook can replace a companion independently of the script. Capture
  -- all generations before calling it, without holding the filesystem lock.
  local extra, existing, reserved = extra_file(stem)
  local review, shada = path .. ".diffview.json", path .. ".shada"
  local files = { [review] = stat(review), [shada] = stat(shada) }
  if not reserved then files[extra] = existing end
  before_delete()
  return locked(path, function()
    if not unchanged(path, version) or vim.fn.delete(path) ~= 0 then return false end
    -- This API returns the result for the main file. Report cleanup
    -- problems independently, and never follow a replaced companion.
    for file, info in pairs(files) do
      if stat(path) then break end
      local ok, err = pcall(remove, file, info)
      if not ok then vim.notify(tostring(err), vim.log.levels.WARN) end
    end
    return true
  end)
end

function M.clear_review(path, version, previous)
  M.if_current(path, version, function()
    remove(path .. ".diffview.json", previous)
  end)
end

function M.check_restore(path)
  local info = stat(path)
  if not info then return end -- let the backend handle a missing session
  if info.type == "link" then info = assert(uv.fs_stat(path)) end
  assert(info.type == "file", "Expected a regular session file: " .. path)
  validate(path, false)
  M.companion(path)
end

local function check_writable(path, current)
  -- Respect mode 0222 even when a privileged editor can bypass it.
  if
    current
    and (
      current.type ~= "file"
      or vim.fn.filewritable(path) ~= 1
      or (vim.fn.has("win32") == 0 and bit.band(current.mode, 146) == 0)
    )
  then
    error("Cannot replace non-regular or read-only session: " .. path)
  end
  return current
end

function M.check_destination(path)
  M.companion(path)
  return check_writable(path, stat(path))
end

-- A private stage keeps both kinds of in-flight script out of the picker.
-- Clean up only our files, including when a newer generation wins.
local function staged(path, name, write)
  local dir = assert(uv.fs_mkdtemp(vim.fs.joinpath(vim.fs.dirname(path), ".save-XXXXXX")))
  local file = vim.fs.joinpath(dir, name)
  local previous = vim.v.this_session
  local ok, result = pcall(write, file)
  if not ok or not result then uv.fs_unlink(file) end
  uv.fs_rmdir(dir)
  if not ok then
    vim.v.this_session = previous
    error(result)
  end
  return result
end

local function replace(file, path, existing)
  if existing and vim.fn.has("win32") == 0 then assert(uv.fs_chmod(file, existing.mode % 512)) end
  local version = assert(stat(file))
  assert(uv.fs_rename(file, path))
  return version
end

-- The layout and its extra commands have separate public names. A crash
-- between their renames may leave the previous commands, but must never
-- expose partially written Vimscript or hold a lock during the write.
function M.publish_extra(path, version, lines)
  if #lines == 0 then
    M.if_current(path, version, function()
      local extra, existing = M.companion(path)
      if existing then remove(extra, existing) end
    end)
    return
  end
  staged(path, "extra.vim", function(file)
    assert(vim.fn.writefile(lines, file) == 0, "Cannot write " .. file)
    return M.if_current(path, version, function()
      -- A hook or another editor may have created a colliding layout.
      local extra, existing = M.companion(path)
      check_writable(extra, existing)
      return replace(file, extra, existing)
    end)
  end)
end

function M.publish(path)
  local previous = vim.v.this_session
  local review
  local version = staged(path, "session.vim", function(file)
    if vim.fn.exists("##SessionWritePre") == 1 then
      vim.api.nvim_exec_autocmds("SessionWritePre", { modeline = false })
    end
    -- Let :mksession serialize the actual argument lists without changing
    -- the user's current argument, local lists or shared global list.
    vim.cmd("noautocmd mksession! " .. vim.fn.fnameescape(file))
    vim.v.this_session = previous
    validate(file, true)
    return locked(path, function()
      -- A hook or concurrent writer may have changed the destination.
      local current = M.check_destination(path)
      -- Remember only the review that predates this publication.
      review = stat(path .. ".diffview.json")
      assert(not review or review.type == "file", "Unsafe review companion for " .. path)
      return replace(file, path, current)
    end)
  end)
  vim.v.this_session = path
  return version, review
end

return M
