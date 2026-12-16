-- Shared read-only window for :WorkspaceInfo and the Markdown guides.
-- Callers supply the lines and any actions to run after the window closes.
local M = {}

-- Right-aligned footers lose the close key first when Neovim clips them.
local function footer(opts, width)
  local full = opts.footer or " q / Esc: close | /: search "
  if vim.fn.strdisplaywidth(full) <= width then return full end
  local short = opts.short_footer or " q close  / search "
  if vim.fn.strdisplaywidth(short) <= width then return short end
  return width >= 9 and " q close " or "q"
end

function M.open(lines, opts)
  opts = opts or {}
  if #lines == 0 then lines = { "" } end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].bufhidden = "wipe"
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
  local width = math.max(1, math.min(100, math.floor(vim.o.columns * 0.9)))
  local max_height = math.max(1, math.floor((vim.o.lines - vim.o.cmdheight) * 0.8))
  local height = math.min(#lines, max_height)
  local function centered_row(rows)
    return math.max(0, math.floor((vim.o.lines - rows - 2) / 2))
  end
  local col = math.max(0, math.floor((vim.o.columns - width - 2) / 2))
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = centered_row(height),
    col = col,
    style = "minimal",
    border = "rounded",
    title = " " .. (opts.title or "Configuration") .. " ",
    title_pos = "center",
    footer = footer(opts, width),
    footer_pos = "right",
  })
  vim.wo[win].wrap = true
  -- Measure at the final width, with the window's actual wrapping options.
  -- A full-height guide already uses all available rows.
  if height < max_height then
    local rows =
      math.min(max_height, vim.api.nvim_win_text_height(win, { max_height = max_height }).all)
    if rows > height then
      vim.api.nvim_win_set_config(
        win,
        { relative = "editor", row = centered_row(rows), col = col, height = rows }
      )
    end
  end
  local function close()
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
      vim.api.nvim_win_close(win, true)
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
      close()
      action.run()
    end, { buf = buf, desc = action.desc })
  end
  if opts.line then vim.api.nvim_win_set_cursor(win, { math.min(opts.line, #lines), 0 }) end
  return { buf = buf, win = win, close = close }
end

return M
