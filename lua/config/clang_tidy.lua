-- clangd has no --config-file for its embedded checks. Invoke the standalone
-- tool explicitly, on saved text only, without --fix or a second save hook.
local util = require("config.util")
local M = {}
local api = vim.api
local policy = require("config.clang_policy")
local pending = {}

local function database(status)
  if not status then return end
  -- Use the original build, never a filtered copy meant for clangd.
  local selection = status.lsp and status.lsp.selection or {}
  local path = status.database or selection.path or selection.requested
  if path then
    assert(
      vim.fs.basename(path) == "compile_commands.json" and vim.fn.filereadable(path) == 1,
      "clang-tidy needs a readable compile_commands.json. Check :ScoperDatabase"
    )
    return path
  end
  assert(not selection.ambiguous, "Select a build with :ScoperDatabase first")
end

-- A saved source, policy or database can change outside Neovim while a
-- check runs. Compare metadata without reading a large database into Lua.
local function stamp(path)
  local stat = path and vim.uv.fs_stat(path)
  if stat then return { stat.dev, stat.ino, stat.size, stat.mtime } end
end

local function context()
  local file = api.nvim_buf_get_name(0)
  assert(vim.bo.filetype == "cpp" or vim.bo.filetype == "c", "Open a C or C++ file first")
  assert(
    vim.bo.buftype == "" and not vim.bo.modified and vim.fn.filereadable(file) == 1,
    "Save the C/C++ file before running :ClangTidy"
  )
  -- status_snapshot includes the active root. Take a single copy of the
  -- scope and use the same selection for the working directory and -p.
  local scoper = package.loaded.scoper
  local status = scoper and scoper.status_snapshot and scoper.status_snapshot()
  local root = status and status.root or require("config.settings").resolve("scope")
  assert(policy.contains(root, file), "File is outside the active project. Check :WorkspaceInfo")
  local config, db = policy.selected(root, "tidy"), database(status)
  return {
    buf = api.nvim_get_current_buf(),
    tick = api.nvim_buf_get_changedtick(0),
    file = file,
    root = root,
    config = config,
    database = db,
    -- Compare revisions without copying entries. A new list followed by
    -- :lolder restores the current ID and tick but changes the tail.
    locations = vim.fn.getloclist(0, { id = 0, changedtick = 0 }),
    tail = vim.fn.getloclist(0, { nr = "$", id = 0, changedtick = 0 }),
    versions = { source = stamp(file), config = stamp(config), database = stamp(db) },
  }
end

local function publish(win, ctx, result)
  local output = (result.stdout or "") .. "\n" .. (result.stderr or "")
  local items = {}
  -- Keep drive letters, spaces and colons in paths. Resolve relative reports
  -- against the process cwd, not the window's potentially different :lcd.
  for line in output:gmatch("[^\r\n]+") do
    local file, row, col, level, msg = line:match("^(.-):(%d+):(%d+): ([%a ]+): (.*)$")
    if file then
      items[#items + 1] = {
        filename = util.anchor_path(file, ctx.root),
        lnum = tonumber(row),
        col = tonumber(col),
        type = level == "warning" and "W" or level == "note" and "I" or "E",
        text = msg,
      }
    end
  end
  -- Append after the newest list even if the user is browsing history.
  vim.fn.setloclist(win, {}, " ", { nr = "$", title = "clang-tidy: " .. ctx.file, items = items })
  local summary = ("clang-tidy: %d locations (:lopen)"):format(#items)
  if not util.process_ok(result) then
    local reason = result.code == 124 and "timed out"
      or ("exit %d, signal %d"):format(result.code, result.signal)
    vim.notify(
      summary .. " — " .. reason .. "\n" .. vim.trim(output):sub(1, 1000),
      vim.log.levels.ERROR
    )
  elseif #items == 0 and vim.trim(output) ~= "" then
    vim.notify(vim.trim(output):sub(1, 1000), vim.log.levels.WARN)
  else
    vim.notify(summary)
  end
end

function M.run()
  local win = api.nvim_get_current_win()
  local ctx = context()
  assert(vim.fn.executable("clang-tidy") == 1, "Install standalone clang-tidy on PATH")
  local cmd = { "clang-tidy", "--quiet", "--use-color=false" }
  if ctx.config then table.insert(cmd, "--config-file=" .. ctx.config) end
  if ctx.database then vim.list_extend(cmd, { "-p", vim.fs.dirname(ctx.database) }) end
  table.insert(cmd, ctx.file)

  -- A slow check belongs to its initiating window, project, build and edit.
  -- Never steal focus or publish an older result over a newer request.
  local job
  job = vim.system(
    cmd,
    { cwd = ctx.root, text = true, timeout = 120000 },
    vim.schedule_wrap(function(result)
      if pending[win] ~= job then return end
      pending[win] = nil
      if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= ctx.buf then return end
      local ok, current = pcall(api.nvim_win_call, win, context)
      if not ok or not vim.deep_equal(current, ctx) then
        vim.notify("Discarded stale clang-tidy results. Run :ClangTidy again.", vim.log.levels.WARN)
        return
      end
      publish(win, ctx, result)
    end)
  )
  if pending[win] then pending[win]:kill(9) end
  pending[win] = job
end

return M
