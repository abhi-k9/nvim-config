-- Mark large buffers before the read so Tree-sitter, folding and the LSP
-- can skip expensive work. Read g:big_file_size in bytes on every open
-- and reread. The default is 1 MiB.
local augroup = require("config.util").augroup

vim.api.nvim_create_autocmd("BufReadPre", {
  group = augroup("big_file_mark"),
  callback = function(args)
    local ok, stats = pcall(vim.uv.fs_stat, vim.api.nvim_buf_get_name(args.buf))
    local limit = tonumber(vim.g.big_file_size) or 1024 * 1024
    if ok and stats and stats.size > limit then
      if not vim.b[args.buf].big_file then
        vim.b[args.buf].big_file_saved_indent = vim.b[args.buf].indent_guide
      end
      vim.b[args.buf].big_file = true
      vim.b[args.buf].indent_guide = false -- blink.indent reads this before drawing
      require("config.bigfile_lsp").detach(args.buf)
      -- Cache the size so the BufReadPost handler doesn't fs_stat again
      -- just to format the notification.
      vim.b[args.buf].big_file_bytes = stats.size
      -- Disable swap before Neovim copies file contents into it. Keep the
      -- original setting across repeated reads of the same large buffer.
      if vim.b[args.buf].big_file_swapfile == nil then
        vim.b[args.buf].big_file_swapfile = vim.bo[args.buf].swapfile
      end
      vim.bo[args.buf].swapfile = false
    elseif vim.b[args.buf].big_file then
      -- A reread can bring the file back under the limit. Restore swap
      -- and the indent guide without overwriting a later user preference.
      if vim.b[args.buf].big_file_swapfile then vim.bo[args.buf].swapfile = true end
      if vim.b[args.buf].indent_guide == false then
        vim.b[args.buf].indent_guide = vim.b[args.buf].big_file_saved_indent
      end
      vim.b[args.buf].big_file_saved_indent = nil
      vim.b[args.buf].big_file = nil
      vim.b[args.buf].big_file_bytes = nil
      vim.b[args.buf].big_file_swapfile = nil
    end
  end,
})

vim.api.nvim_create_autocmd("BufReadPost", {
  group = augroup("big_file_apply"),
  callback = function(args)
    if not vim.b[args.buf].big_file then return end
    -- Keep these changes local to the window displaying the large file.
    vim.opt_local.foldmethod = "manual"
    vim.opt_local.spell = false
    vim.notify(
      ("big_file mode: %s (%.1f MB)"):format(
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
