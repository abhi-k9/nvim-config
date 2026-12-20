-- Mark large buffers before the read so Tree-sitter, folding and the LSP
-- can skip expensive work. Read g:big_file_size in bytes on every open
-- and reread. The default is 1 MiB.
local augroup = require("config.util").augroup
local recovery = require("config.bigfile_recovery")
recovery.setup()

vim.api.nvim_create_autocmd("BufReadPre", {
  group = augroup("big_file_mark"),
  callback = function(args)
    local path = recovery.filename(args.buf)
    if not path then return end
    local ok, stats = pcall(vim.uv.fs_stat, path)
    local limit = recovery.size_limit()
    if ok and stats and stats.type == "file" and stats.size > limit then
      if not vim.b[args.buf].big_file then
        vim.b[args.buf].big_file_saved_indent = vim.b[args.buf].indent_guide
      end
      vim.b[args.buf].big_file = true
      vim.b[args.buf].indent_guide = false -- blink.indent reads this before drawing
      require("config.bigfile_lsp").detach(args.buf)
      -- Cache the size so the BufReadPost handler doesn't fs_stat again
      -- just to format the notification.
      vim.b[args.buf].big_file_bytes = stats.size
      recovery.before_read(args.buf, true)
    elseif vim.b[args.buf].big_file then
      -- Restore only the options we changed when a reread falls below the limit.
      recovery.before_read(args.buf, false)
      if vim.b[args.buf].indent_guide == false then
        vim.b[args.buf].indent_guide = vim.b[args.buf].big_file_saved_indent
      end
      vim.b[args.buf].big_file_saved_indent = nil
      vim.b[args.buf].big_file = nil
      vim.b[args.buf].big_file_bytes = nil
    end
  end,
})

-- WinNew follows WinLeave. A new tab has no previous window of its own,
-- so :tab split inherits from the active window of the previous tab.
local function split_source()
  local previous = vim.fn.win_getid(vim.fn.winnr("#"))
  if previous ~= 0 then return previous end
  local tab = vim.fn.tabpagenr("#")
  if tab > 0 then return vim.fn.win_getid(vim.fn.tabpagewinnr(tab), tab) end
end

-- Neovim remembers local options for each (window, buffer) pair, even
-- while that window shows another file. Keep its originals with the buffer
-- and restore only options still set to the values we installed.
local function update_windows(buf, event)
  local large, saved = vim.b[buf].big_file, vim.b[buf].big_file_windows
  if not large and not saved then return end
  saved = saved or {}
  local wins = event == "BufReadPost" and vim.fn.win_findbuf(buf)
    or { vim.api.nvim_get_current_win() }
  -- A new split inherits the source window's already limited options.
  local parent = event == "WinNew" and saved[tostring(split_source())]
  for _, win in ipairs(wins) do
    if vim.api.nvim_win_get_buf(win) == buf and vim.api.nvim_win_get_config(win).relative == "" then
      local id, wo = tostring(win), vim.wo[win][0]
      local before = saved[id]
      if large and not before then
        saved[id] = {
          foldmethod = parent and wo.foldmethod == "manual" and parent.foldmethod or wo.foldmethod,
          spell = wo.spell or (parent and parent.spell) or false,
        }
        wo.foldmethod, wo.spell = "manual", false
      elseif not large and before then
        if wo.foldmethod == "manual" then wo.foldmethod = before.foldmethod end
        if not wo.spell then wo.spell = before.spell end
        saved[id] = nil
      end
    end
  end
  for id in pairs(saved) do
    if not vim.api.nvim_win_is_valid(tonumber(id)) then saved[id] = nil end
  end
  vim.b[buf].big_file_windows = next(saved) and saved or nil
end

vim.api.nvim_create_autocmd({ "BufReadPost", "BufWinEnter", "WinNew" }, {
  group = augroup("big_file_apply"),
  callback = function(args)
    update_windows(args.buf, args.event)
    if args.event ~= "BufReadPost" or not vim.b[args.buf].big_file then return end
    recovery.watch(args.buf)
    vim.notify(
      ("big_file mode: %s (%.1f MiB)"):format(
        vim.fn.fnamemodify(vim.api.nvim_buf_get_name(args.buf), ":t"),
        (vim.b[args.buf].big_file_bytes or 0) / 1048576
      ),
      vim.log.levels.INFO
    )
  end,
})

-- Runtime ftplugins can start Tree-sitter during FileType. Stop it before
-- the first redraw of a newly displayed file. A hidden read or a later
-- filetype change can lack BufWinEnter, so keep one deferred fallback.
local function stop_highlight(buf)
  if not vim.api.nvim_buf_is_valid(buf) or not vim.b[buf].big_file_stop_pending then return end
  vim.b[buf].big_file_stop_pending = nil
  -- A rapid reread can restore normal highlighting before this runs.
  if vim.api.nvim_buf_is_loaded(buf) and vim.b[buf].big_file then
    vim.treesitter.stop(buf)
    vim.bo[buf].syntax = ""
  end
end

vim.api.nvim_create_autocmd({ "BufReadPost", "FileType", "BufWinEnter" }, {
  group = augroup("big_file_highlight"),
  callback = function(ev)
    local buf = ev.buf
    if ev.event == "BufWinEnter" then return stop_highlight(buf) end
    if not vim.b[buf].big_file or vim.b[buf].big_file_stop_pending then return end
    vim.b[buf].big_file_stop_pending = true
    vim.schedule(function()
      stop_highlight(buf)
    end)
  end,
})
