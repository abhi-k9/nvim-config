-- Diffview+ stores review tabs beside the session in a .diffview.json file.
-- Diffview stages each write privately but returns nil even on failure.
-- Check publication or removal while AutoSession still holds the lock.
local function write_review(callback, ev, path)
  if require("diffview.config").get_config().restore_session == false then return callback(ev) end
  local file = path .. ".diffview.json"
  local before = vim.uv.fs_lstat(file)
  local lib = package.loaded["diffview.lib"]
  local recording = vim.iter(lib and lib.views or {}):any(function(view)
    return view._session_record and view.tabpage and vim.api.nvim_tabpage_is_valid(view.tabpage)
  end)
  callback(ev)
  local after, err, code = vim.uv.fs_lstat(file)
  if recording then
    assert(
      after and after.size > 0 and not require("config.util").same_file_version(before, after),
      "Diffview did not publish the review: " .. file
    )
  else
    assert(code == "ENOENT", err or "Diffview did not clear the review: " .. file)
  end
end

-- Call the original listener so Diffview also updates its restore state.
-- Only the editor that still owns this save may update the review file.
local function save_review(callback, ev)
  local session = package.loaded["auto-session"]
  if session and ev.event == "SessionWritePost" then
    local managed = session.with_current_save(function(path)
      write_review(callback, ev, path)
    end)
    -- false means the save failed or another save took over.
    -- Only nil falls through to the native :mksession listener.
    if managed ~= nil then return end
  elseif session and vim.v.this_session ~= "" then
    -- A different editor can replace the script after Diffview's ExitPre
    -- snapshot. Only the managed SessionWritePost knows which writer owns it.
    local root = vim.fn.fnamemodify(session.get_root_dir(), ":p")
    local active_dir = vim.fs.dirname(vim.v.this_session)
    if require("config.util").same_directory_path(root, active_dir) then return end
  end
  return callback(ev)
end

return function()
  local api = vim.api
  local group = "diffview_session"
  if vim.fn.exists("#" .. group) == 0 then return end
  local desc = "Guard Diffview session ownership"
  local events = { "VimLeave", "SessionWritePost" }
  for _, cmd in ipairs(api.nvim_get_autocmds({ group = group, event = events })) do
    local callback = cmd.callback
    if type(callback) == "function" and cmd.desc ~= desc then
      api.nvim_del_autocmd(cmd.id)
      api.nvim_create_autocmd(cmd.event, {
        group = group,
        desc = desc,
        pattern = cmd.pattern,
        once = cmd.once,
        callback = function(ev)
          return save_review(callback, ev)
        end,
      })
    end
  end
end
