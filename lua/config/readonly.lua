-- Shared read-only window for :WorkspaceInfo and the Markdown guides.
-- Callers supply the lines and any actions to run after the window closes.
local M = {}

-- Right-aligned footers lose the close key first when Neovim clips them.
local function footer(opts, width)
  local full = opts.footer or " q / Esc: close | /: search "
  if vim.fn.strdisplaywidth(full) <= width then return full end
  if opts.medium_footer and vim.fn.strdisplaywidth(opts.medium_footer) <= width then
    return opts.medium_footer
  end
  local short = opts.short_footer or " q close  / search "
  if vim.fn.strdisplaywidth(short) <= width then return short end
  if opts.tiny_footer and vim.fn.strdisplaywidth(opts.tiny_footer) <= width then
    return opts.tiny_footer
  end
  return width >= 9 and " q close " or "q"
end

-- Keymaps are buffer-local, but :split and :sbuffer can show the same
-- report in several windows. Dismiss the invoking window only.
function M.dismiss()
  if vim.bo.modified then
    vim.notify("Buffer has changes. Save them before closing this window.", vim.log.levels.WARN)
    return
  end
  local ok, err = pcall(vim.cmd.close)
  if ok then return true end
  -- :only can leave a help page as the last real window. Switch buffers
  -- there without quitting Neovim, deleting the page or opening a file.
  if tostring(err):match("E444:") or tostring(err):match("E5601:") then
    local alt = vim.fn.bufnr("#")
    if
      alt > 0
      and vim.api.nvim_buf_is_loaded(alt)
      and vim.bo[alt].buflisted
      and (
        require("config.util").is_file_buffer(alt)
        or (vim.bo[alt].buftype == "" and vim.api.nvim_buf_get_name(alt) == "")
      )
    then
      ok, err = pcall(vim.api.nvim_win_set_buf, 0, alt)
    else
      ok, err = pcall(vim.cmd.enew)
    end
  end
  if not ok then
    vim.notify(
      "Cannot dismiss this window. Try :new or :buffer. " .. tostring(err),
      vim.log.levels.WARN
    )
  end
  return ok
end

function M.open(lines, opts)
  opts = opts or {}
  if #lines == 0 then lines = { "" } end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].modeline = false
  -- Set the filetype without starting language servers, parsers or
  -- installers when the user opens a guide.
  vim.api.nvim_buf_call(buf, function()
    vim.api.nvim_cmd({
      cmd = "setlocal",
      args = { "filetype=" .. (opts.filetype or "config-info") },
      mods = { noautocmd = true },
    }, {})
  end)
  vim.bo[buf].modifiable = false
  local count, win = #lines, nil
  local function layout()
    -- A report can be repurposed or closed while another window has focus.
    if win and (not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_buf(win) ~= buf) then
      return true
    end
    local width = math.max(1, math.min(100, math.floor(vim.o.columns * 0.9)))
    local limit = math.max(1, math.floor((vim.o.lines - vim.o.cmdheight) * 0.8))
    local height = math.min(count, limit)
    local function geometry(rows)
      return {
        relative = "editor",
        width = width,
        height = rows,
        row = math.max(0, math.floor((vim.o.lines - rows - 2) / 2)),
        col = math.max(0, math.floor((vim.o.columns - width - 2) / 2)),
        footer = footer(opts, width),
        footer_pos = "right",
      }
    end
    if win then
      vim.api.nvim_win_set_config(win, geometry(height))
    else
      local config = geometry(height)
      config.style, config.border = "minimal", "rounded"
      config.title, config.title_pos = " " .. (opts.title or "Configuration") .. " ", "center"
      win = vim.api.nvim_open_win(buf, true, config)
      vim.wo[win].wrap = true
    end
    -- Measure wrapped rows after applying the new width.
    if height < limit then
      local rows = vim.api.nvim_win_text_height(win, { max_height = limit }).all
      if rows > height then vim.api.nvim_win_set_config(win, geometry(math.min(rows, limit))) end
    end
  end
  layout()
  local resize = vim.api.nvim_create_autocmd("VimResized", { callback = layout })
  vim.api.nvim_create_autocmd("BufWipeout", {
    buffer = buf,
    once = true,
    callback = function()
      pcall(vim.api.nvim_del_autocmd, resize)
    end,
  })
  local function close()
    if vim.api.nvim_get_current_buf() == buf then return M.dismiss() end
    -- A refresh callback can outlive focus. Only close its own original
    -- float, never an unrelated split or a window reused for another buffer.
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
      vim.api.nvim_win_close(win, true)
      return true
    end
  end
  for _, key in ipairs({ "q", "<Esc>" }) do
    vim.keymap.set(
      "n",
      key,
      close,
      { buf = buf, nowait = true, silent = true, desc = "Close this reference" }
    )
  end
  for key, action in pairs(opts.actions or {}) do
    vim.keymap.set("n", key, function()
      if close() then action.run() end
    end, { buf = buf, desc = action.desc })
  end
  if opts.line then vim.api.nvim_win_set_cursor(win, { math.min(opts.line, #lines), 0 }) end
  return { buf = buf, win = win, close = close }
end

return M
