-- External files are machine-local preferences. Keep them out of the source
-- tree and Scoper's store, independent of the named scope and build selection.
local M = {}
local uv = vim.uv
local settings = require("config.settings")
local util = require("config.util")
local directory = vim.fn.stdpath("state") .. "/clang-policies"

local function key(path)
  path = vim.fs.normalize(path, { plain = true })
  return vim.fn.has("win32") == 1 and path:lower() or path
end

-- :wall can format buffers from a previous project. Check real parents too,
-- including for a new file that has no realpath yet.
function M.contains(root, file)
  if not file or file == "" then return false end
  local project = uv.fs_realpath(root)
  if not project then return false end
  local path, _, code = uv.fs_realpath(file)
  if not path then
    -- realpath also reports ENOENT for a dangling symlink. Only a missing
    -- directory entry can safely inherit its parent's project policy.
    if code ~= "ENOENT" then return false end
    local _, _, missing = uv.fs_lstat(file)
    if missing ~= "ENOENT" then return false end
    local dir = uv.fs_realpath(vim.fs.dirname(file))
    if not dir then return false end
    path = util.join_relative(dir, vim.fs.basename(file))
  end
  return vim.startswith(key(path), util.join_relative(key(project), ""))
end

local function record(root, kind)
  return directory .. "/" .. vim.fn.sha256(key(uv.fs_realpath(root) or root)) .. "." .. kind
end

local function read(path)
  local stat, err, code = uv.fs_lstat(path)
  if code == "ENOENT" then return end
  assert(stat, err)
  assert(stat.type == "file" and stat.size <= 131072, "Invalid Clang selection record")
  local lines = vim.fn.readfile(path, "", 2)
  local value = lines[1]
  assert(
    #lines == 1
      and (value:sub(1, 1) == "/" or (vim.fn.has("win32") == 1 and value:match("^%a:/")))
      and not value:find("%c"),
    "Invalid Clang selection path"
  )
  return value
end

local function readable(path)
  local stat = uv.fs_stat(path)
  return stat and stat.type == "file" and vim.fn.filereadable(path) == 1
end

-- A rename publishes one complete choice. Two editors changing different
-- tools cannot overwrite one another's settings.
local function save(path, value)
  vim.fn.mkdir(directory, "p", 448)
  local fd, temp = uv.fs_mkstemp(path .. ".XXXXXX")
  assert(fd, temp)
  local written, err = uv.fs_write(fd, value, 0)
  local closed, close_err = uv.fs_close(fd)
  local ok, rename_err
  if closed and written == #value then
    ok, rename_err = uv.fs_rename(temp, path)
  end
  if not ok then
    uv.fs_unlink(temp)
    error(err or close_err or rename_err or "Incomplete Clang selection write")
  end
end

function M.select(kind, opts)
  local root = settings.resolve("scope")
  local file = record(root, kind)
  local arg = opts.fargs[1]
  local value
  if opts.bang then
    assert(not arg, "Use ! without a path to clear the selection")
    local ok, err, code = uv.fs_unlink(file)
    assert(ok or code == "ENOENT", err)
  elseif arg then
    value = util.absolute_path(arg, root)
    assert(not value:find("%c") and readable(value), "Expected a readable file: " .. value)
    save(file, value)
  else
    value = read(file)
  end
  local missing = value and not readable(value)
  vim.notify(
    ("clang-%s [%s] %s%s"):format(
      kind,
      root,
      value or "automatic discovery",
      missing and " (unavailable)" or ""
    ),
    missing and vim.log.levels.WARN or vim.log.levels.INFO
  )
end

function M.selected(root, kind)
  local value = read(record(root, kind))
  if value then
    assert(readable(value), "Reselect or clear missing clang-" .. kind .. " file: " .. value)
  end
  return value
end

function M.style(file, inspect)
  if not uv.fs_stat(directory) then return end
  -- :FormatInfo must never run a user-supplied root resolver.
  if
    inspect
    and not package.loaded.scoper
    and type(settings.project_root_setting()) == "function"
  then
    return "computed on invocation"
  end
  local root = settings.resolve("scope")
  if M.contains(root, file) then return M.selected(root, "format") end
end

return M
