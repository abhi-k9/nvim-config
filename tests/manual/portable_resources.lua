-- Shared by the portable lifecycle and C++ probes. Keep filenames and
-- command text out of artifacts. Collection is explicit at idle boundaries.
local M = {}

function M.terminal_jobs()
  local jobs = 0
  for _, channel in ipairs(vim.api.nvim_list_chans()) do
    if channel.mode == "terminal" and channel.stream == "job" and channel.exitcode == -1 then
      jobs = jobs + 1
    end
  end
  return jobs
end

function M.snapshot(collect)
  if collect then collectgarbage("collect") end
  local snapshot = {
    lua_kib = math.floor(collectgarbage("count")),
    buffers = #vim.api.nvim_list_bufs(),
    loaded_buffers = 0,
    windows = #vim.api.nvim_list_wins(),
    tabs = #vim.api.nvim_list_tabpages(),
    timers = 0,
    active_timers = 0,
    processes = 0,
    terminal_jobs = M.terminal_jobs(),
    lsp_clients = #vim.lsp.get_clients(),
    plugins = package.loaded.lazy and require("lazy").stats().loaded or 0,
    listed_buffers = 0,
    namespaces = vim.tbl_count(vim.api.nvim_get_namespaces()),
    highlighters = vim.tbl_count(vim.treesitter.highlighter.active),
    attachments = 0,
    pending_requests = 0,
    orphans = 0,
    log_bytes = (vim.uv.fs_stat(vim.lsp.log.get_filename()) or {}).size or 0,
    groups = {},
    ungrouped = vim.empty_dict(),
    diagnostic_buffers = vim.empty_dict(),
  }
  local rss = vim.uv.resident_set_memory()
  if rss then snapshot.rss_kib = math.floor(rss / 1024) end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[buf].buflisted then snapshot.listed_buffers = snapshot.listed_buffers + 1 end
    if vim.api.nvim_buf_is_loaded(buf) then
      snapshot.loaded_buffers = snapshot.loaded_buffers + 1
    end
  end
  for _, client in ipairs(vim.lsp.get_clients()) do
    snapshot.pending_requests = snapshot.pending_requests + vim.tbl_count(client.requests)
    for buf in pairs(client.attached_buffers) do
      snapshot.attachments = snapshot.attachments + 1
      if not vim.api.nvim_buf_is_loaded(buf) then snapshot.orphans = snapshot.orphans + 1 end
    end
  end
  -- luv exposes its own handles. Neovim's native jobs are counted via
  -- channel metadata instead. Don't call jobwait() inside a snapshot.
  vim.uv.walk(function(handle)
    if handle:is_closing() then return end
    local kind = handle:get_type()
    if kind == "timer" then
      snapshot.timers = snapshot.timers + 1
      if handle:is_active() then snapshot.active_timers = snapshot.active_timers + 1 end
    elseif kind == "process" then
      snapshot.processes = snapshot.processes + 1
    end
  end)
  local hooks = vim.api.nvim_get_autocmds({})
  snapshot.autocmds = #hooks
  for _, item in ipairs(hooks) do
    local name = item.group_name or "ungrouped"
    snapshot.groups[name] = (snapshot.groups[name] or 0) + 1
    if item.buf and not vim.api.nvim_buf_is_valid(item.buf) then
      snapshot.orphans = snapshot.orphans + 1
    end
    if name == "nvim.diagnostic.buf_wipeout" then
      -- Neovim 0.13 creates this on the first diagnostic access per
      -- buffer. A new valid owner is different from a duplicate handler.
      local buf = item.buf
      assert(buf and vim.api.nvim_buf_is_valid(buf), "orphaned diagnostic handler")
      local id = tostring(buf)
      assert(not snapshot.diagnostic_buffers[id], "duplicate diagnostic handler for #" .. id)
      snapshot.diagnostic_buffers[id] = vim.bo[buf].filetype
    elseif not item.group then
      -- Include the event and site without publishing temporary paths or
      -- arbitrary command text in a retained artifact.
      local info = type(item.callback) == "function" and debug.getinfo(item.callback, "S")
      local file = info and info.source:match("([^/\\]+%.lua)$")
      local site = file and file .. ":" .. info.linedefined or (info and "Lua" or "command")
      local key = item.event .. " " .. site
      snapshot.ungrouped[key] = (snapshot.ungrouped[key] or 0) + 1
    end
  end
  snapshot.control_handlers = snapshot.groups.DAPUIControls or 0
  return snapshot
end

return M
