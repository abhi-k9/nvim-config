local api = vim.api
local buffers = require("config.bufferline")

-- Right-click and <leader>bm share one menu. Keep the active request here
-- so opening a new menu cancels a queued action from the previous one,
-- even if Lazy has rebuilt the Bufferline options.
local current

local function owns_window(menu)
  return api.nvim_win_is_valid(menu.win) and api.nvim_win_get_buf(menu.win) == menu.buf
end

-- Preserve the end of a long filename, including its extension. Split on
-- character boundaries so a narrow menu never cuts through a UTF-8 sequence.
local function menu_title(prompt, width)
  if vim.fn.strdisplaywidth(prompt) + 2 <= width then return " " .. prompt .. " " end
  local chars = vim.fn.split(prompt, [[\zs]])
  local space = width - vim.fn.strdisplaywidth(" … ")
  local start = #chars + 1
  while start > 1 do
    space = space - vim.fn.strdisplaywidth(chars[start - 1])
    if space < 0 then break end
    start = start - 1
  end
  return " …" .. table.concat(chars, "", start) .. " "
end

local function show_menu(actions, prompt, anchor, target)
  if current and owns_window(current) then api.nvim_win_close(current.win, true) end
  local source_win = api.nvim_get_current_win()
  -- Right-clicking the strip can target a different buffer than the one
  -- in the source window. Either can change while the action is queued.
  local source_buf = api.nvim_get_current_buf()
  local source_tab = api.nvim_get_current_tabpage()

  -- Reserve a cell on each side for the rounded border. Short
  -- screens scroll the actions, keeping all number keys available.
  prompt = vim.fn.strtrans(prompt)
  local width = math.max(28, vim.fn.strdisplaywidth(prompt) + 4)
  local lines = {}
  for i, item in ipairs(actions) do
    lines[i] = string.format("  %d. %s", i, item[1])
    width = math.max(width, vim.fn.strdisplaywidth(lines[i]) + 1)
  end
  local rows = vim.o.lines - vim.o.cmdheight
  local height = math.max(1, math.min(#lines, rows - 2))
  width = math.max(1, math.min(width, vim.o.columns - 2))

  local buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  -- stylua: ignore start
  vim.bo[buf].modifiable = false
  vim.bo[buf].buftype    = "nofile"
  vim.bo[buf].bufhidden  = "wipe"
  -- stylua: ignore end

  -- Both positions are one-based screen coordinates. Use the row as-is
  -- to put the zero-based float just below the pointer or cursor.
  local row, col
  if anchor == "cursor" then
    row, col = vim.fn.screenrow(), vim.fn.screencol()
  else
    local mp = vim.fn.getmousepos()
    row, col = mp.screenrow, mp.screencol
  end
  -- Move the menu above or to the left if it would run off the screen.
  if row + height + 2 > rows then row = math.max(0, row - height - 2) end
  col = math.max(0, math.min(col, vim.o.columns - width - 2))

  local win = api.nvim_open_win(buf, true, {
    -- stylua: ignore start
    relative   = "editor",
    row        = row,
    col        = col,
    width      = width,
    height     = height,
    style      = "minimal",
    title      = menu_title(prompt, width),
    title_pos  = "center",
    border     = "rounded",
    footer     = " q / Esc: close ",
    footer_pos = "right",
    -- stylua: ignore end
  })
  local request = { win = win, buf = buf }
  current = request
  -- stylua: ignore start
  vim.wo[win].wrap            = false
  vim.wo[win].cursorline      = true
  vim.wo[win].number          = false
  vim.wo[win].relativenumber  = false
  -- stylua: ignore end
  api.nvim_win_set_cursor(win, { 1, 0 })

  local function close()
    if owns_window(request) then api.nvim_win_close(win, true) end
  end

  local function valid()
    return request == current
      and api.nvim_buf_is_valid(target)
      and vim.bo[target].buflisted
      and api.nvim_win_is_valid(source_win)
      and api.nvim_win_get_buf(source_win) == source_buf
      and api.nvim_win_get_tabpage(source_win) == source_tab
      and api.nvim_get_current_tabpage() == source_tab
  end

  local function run(action)
    if valid() then api.nvim_set_current_win(source_win) end
    -- Window-entry hooks can remove the target or change tabs too.
    if not valid() or api.nvim_get_current_win() ~= source_win then
      vim.notify("Buffer action cancelled: its buffer, window or tab changed", vim.log.levels.INFO)
      return
    end
    action()
  end

  local function pick(idx)
    if request ~= current or not owns_window(request) then return end
    close()
    -- Finish tearing down the float before an action opens another window.
    vim.schedule(function()
      local ok, err = pcall(run, actions[idx][2])
      if not ok then vim.notify("Buffer action failed: " .. tostring(err), vim.log.levels.WARN) end
    end)
  end

  -- Number keys select an action even when it has scrolled out of view.
  for i = 1, math.min(#actions, 9) do
    vim.keymap.set("n", tostring(i), function()
      pick(i)
    end, { buf = buf, nowait = true, silent = true, desc = actions[i][1] })
  end
  vim.keymap.set("n", "<CR>", function()
    pick(api.nvim_win_get_cursor(win)[1])
  end, {
    buf = buf,
    nowait = true,
    silent = true,
    desc = "Run selected buffer action",
  })
  -- stylua: ignore start
  vim.keymap.set("n", "q",     close, { buf = buf, nowait = true, silent = true, desc = "Close buffer menu" })
  vim.keymap.set("n", "<Esc>", close, { buf = buf, nowait = true, silent = true, desc = "Close buffer menu" })
  -- stylua: ignore end

  -- Also close the menu if the user clicks anywhere outside it.
  api.nvim_create_autocmd({ "BufLeave", "WinLeave" }, {
    buf = buf,
    once = true,
    callback = close,
  })
end

-- Keyboard opens the current buffer's menu at the cursor. A mouse click
-- supplies the clicked buffer and defaults to the pointer position.
return function(bufnum, anchor)
  if not bufnum then
    bufnum, anchor = api.nvim_get_current_buf(), "cursor"
    if not vim.bo[bufnum].buflisted then
      vim.notify("No bufferline tab for this buffer", vim.log.levels.WARN)
      return
    end
  elseif not api.nvim_buf_is_valid(bufnum) or not vim.bo[bufnum].buflisted then
    vim.notify("This buffer is no longer available", vim.log.levels.INFO)
    return
  end
  local name = api.nvim_buf_get_name(bufnum)
  local short = name ~= "" and vim.fn.fnamemodify(name, ":t") or "[No Name]"

  -- Copy when the queued action runs. A rename can make the menu title stale.
  local function copy_path(modifier)
    return function()
      local current_name = api.nvim_buf_get_name(bufnum)
      if current_name == "" then
        vim.notify("This buffer has no filename to copy", vim.log.levels.INFO)
        return
      end
      local p = vim.fn.fnamemodify(current_name, modifier)
      vim.fn.setreg("+", p)
      vim.notify("Copied: " .. p, vim.log.levels.INFO)
    end
  end

  local line = require("bufferline")
  local pinned = line.is_pinned(bufnum)
  local pin_action = pinned and "Unpin buffer" or "Pin buffer"
  local actions = {
    -- stylua: ignore start
    { "Open in vsplit", function() buffers.open(bufnum, "vertical") end },
    { "Open in hsplit", function() buffers.open(bufnum, "horizontal") end },
    { "Copy absolute path", copy_path(":p") },
    { "Copy relative path", copy_path(":.") },
    { "Copy filename", copy_path(":t") },
    { pin_action, function()
      -- Honor the displayed action even if another shortcut got there first.
      if line.is_pinned(bufnum) == pinned then line.toggle_pin(bufnum) end
    end },
    { "Close", function() line.close(bufnum) end },
    -- stylua: ignore end
    {
      "Close others",
      function()
        if buffers.open(bufnum) then line.close_others() end
      end,
    },
  }

  show_menu(actions, "Buffer: " .. short, anchor, bufnum)
end
