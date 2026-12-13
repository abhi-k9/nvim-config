-- One snapshot per plugin setup. A later setup must not inherit a
-- pending reopen from a previous save or load debugger modules at startup.
local function active_debug_session()
  local dap = package.loaded.dap
  if type(dap) == "table" and type(dap.session) == "function" then return dap.session() end
end

local dap_filetypes = {
  dapui_watches = true,
  dapui_stacks = true,
  dapui_breakpoints = true,
  dapui_scopes = true,
  dapui_console = true,
  ["dap-repl"] = true,
}

local api = vim.api

-- The backend can exempt whole filetypes or buftypes only. Diffview's
-- index and revision panes use the file's language and share acwrite or
-- nowrite with unrelated plugins. Keep just its URI windows so a fresh
-- editor can load the review, even with the file panel hidden.
local function prepare_autosave()
  for _, win in ipairs(api.nvim_list_wins()) do
    if api.nvim_win_is_valid(win) then
      local buf = api.nvim_win_get_buf(win)
      local bo, name = vim.bo[buf], api.nvim_buf_get_name(buf)
      if
        -- Ordinary windows can hold a draft or be a tab's only editor.
        bo.buftype ~= ""
        and bo.buftype ~= "terminal"
        and not bo.modified
        and bo.filetype ~= "neo-tree"
        and not dap_filetypes[bo.filetype]
        and not vim.startswith(name, "diffview://")
        and vim.fn.filereadable(name) == 0
      then
        -- Neovim refuses to close the last window. A WinClosed hook may
        -- also dispose of other windows in the snapshot.
        pcall(api.nvim_win_close, win, false)
      end
    end
  end
end

-- Neo-tree's close command only visits the current tab. Other tabs would
-- serialize an empty scratch window with a neo-tree filename. Use each
-- tab's own source state without switching tabs or loading an unused tree.
local function close_trees(trees)
  local command = package.loaded["neo-tree.command"]
  if not command then return end
  local active = api.nvim_get_current_tabpage()
  for _, tab in ipairs(api.nvim_list_tabpages()) do
    local found = false
    local selected = api.nvim_tabpage_get_win(tab)
    for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
      local buf = api.nvim_win_get_buf(win)
      local source = vim.b[buf].neo_tree_source
      if source and vim.bo[buf].filetype == "neo-tree" then
        found = true
        trees[#trees + 1] = {
          tab = tab,
          win = win,
          source = source,
          position = vim.b[buf].neo_tree_position,
          active = tab == active,
          focused = selected == win,
        }
      end
    end
    if found then
      local ok, err = pcall(api.nvim_win_call, selected, function()
        command.execute({ action = "close" })
      end)
      if not ok then vim.notify(tostring(err), vim.log.levels.WARN) end
    end
  end
end

local function restore_tree(tree, failed)
  -- A successful save has always closed the active tab's explorer.
  if tree.active and not failed then return end
  if not api.nvim_tabpage_is_valid(tree.tab) then return end
  local command = package.loaded["neo-tree.command"]
  if not command then return end
  local win = api.nvim_tabpage_get_win(tree.tab)
  if tree.position == "current" then
    if not api.nvim_win_is_valid(tree.win) then return end
    win = tree.win
  end
  -- A hook may have opened a different source while the save was pending.
  for _, other in ipairs(api.nvim_tabpage_list_wins(tree.tab)) do
    local b = vim.b[api.nvim_win_get_buf(other)]
    if b.neo_tree_position == tree.position or b.neo_tree_source == tree.source then return end
  end
  local function show()
    command.execute({
      source = tree.source,
      position = tree.position,
      reveal = false,
      action = tree.focused and "focus" or "show",
    })
  end
  if tree.tab == api.nvim_get_current_tabpage() then
    show()
  else
    api.nvim_win_call(win, show)
  end
end

return function()
  local trees
  local function close_explorers()
    trees = {}
    close_trees(trees)
  end

  -- Only layouts that a mid-session save actually closed are reopened.
  local pending
  local function close()
    -- An unused debugger must stay unloaded during save/quit.
    local dapui, dap = package.loaded.dapui, package.loaded.dap
    local ok_ui = type(dapui) == "table" and type(dapui.close) == "function"
    local session = active_debug_session()
    local quitting = vim.v.exiting ~= vim.NIL
    pending = nil
    if ok_ui and not quitting then
      -- There is no public visibility getter. Guard the pinned layout
      -- state and use public open({layout=...}) to restore the exact
      -- subset, including post-mortem panels with no active session.
      local windows = package.loaded["dapui.windows"]
      local layouts = type(windows) == "table" and windows.layouts
      local saved = { layouts = {}, session = session, win = vim.api.nvim_get_current_win() }
      for i, layout in ipairs(type(layouts) == "table" and layouts or {}) do
        local ok, visible = pcall(function()
          return layout:is_open()
        end)
        if ok and visible then
          local tab = vim.api.nvim_get_current_tabpage()
          local wins = type(layout.opened_wins) == "table" and layout.opened_wins or {}
          for index, win in ipairs(wins) do
            if vim.api.nvim_win_is_valid(win) then
              tab = vim.api.nvim_win_get_tabpage(win)
              if win == saved.win then saved.focus = { layout = layout, index = index } end
            end
          end
          saved.layouts[#saved.layouts + 1] = { layout = i, tab = tab }
        end
      end
      pending = saved
    end
    local function is_dap_buf(buf)
      -- A regular file can legitimately contain "[dap-" in its path.
      -- Only runtime buffers may be closed/wiped as debugger state.
      if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype == "" then return false end
      local name = vim.api.nvim_buf_get_name(buf)
      return dap_filetypes[vim.bo[buf].filetype] or name:match("%[dap%-") or name:match("%[dap_")
    end
    -- Close DAP UI panels (watches, stacks, breakpoints, scopes, console).
    if ok_ui then pcall(dapui.close) end
    if quitting then
      -- Quitting: terminate the debuggee (tears down [dap-terminal];
      -- asynchronous, hence the wipe below), then force-wipe every
      -- [dap-*] buffer so the session script can't try to recreate one.
      if session then pcall(dap.terminate) end
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if is_dap_buf(buf) then pcall(vim.api.nvim_buf_delete, buf, { force = true }) end
      end
    else
      -- A save WHILE Neovim keeps running (:AutoSession save, switching
      -- sessions): terminating here killed the program being debugged.
      -- Only close the windows showing [dap-*] buffers — mksession
      -- records windows, and these buffers are unlisted/terminal ones
      -- it doesn't recreate otherwise — and reopen the UI afterwards
      -- on save completion, including a veto or a failed write.
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        -- Closing one panel can synchronously close another via WinClosed.
        if vim.api.nvim_win_is_valid(win) and is_dap_buf(vim.api.nvim_win_get_buf(win)) then
          pcall(vim.api.nvim_win_close, win, true)
        end
      end
    end
  end
  local function reopen_debugger()
    local saved = pending
    pending = nil
    if not saved or #saved.layouts == 0 then return end
    local function owns_layouts()
      return vim.v.exiting == vim.NIL and active_debug_session() == saved.session
    end
    if not owns_layouts() then return end
    local dapui = package.loaded.dapui
    if type(dapui) ~= "table" or type(dapui.open) ~= "function" then return end
    local fallback = vim.api.nvim_get_current_win()
    -- Opening a higher-index layout makes dapui rebuild lower ones in
    -- the current tab. Restore in reverse order to preserve their tabs.
    for i = #saved.layouts, 1, -1 do
      if not owns_layouts() then break end
      local entry = saved.layouts[i]
      if vim.api.nvim_tabpage_is_valid(entry.tab) then
        pcall(function()
          vim.api.nvim_set_current_tabpage(entry.tab)
          -- TabEnter hooks can also change the focused debug session.
          if owns_layouts() then dapui.open({ layout = entry.layout }) end
        end)
      end
    end
    -- A focused debugger split has a new window ID after open().
    local win = saved.win
    if saved.focus and owns_layouts() then
      win = saved.focus.layout.opened_wins[saved.focus.index] or win
    end
    if not vim.api.nvim_win_is_valid(win) then win = fallback end
    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_set_current_win(win) end
  end
  -- A companion can fail after the layout is published. Restore the UI
  -- on any failure and leave file recovery to the session owner.
  local function complete(result)
    local saved = trees
    trees = nil
    local ok, err = pcall(reopen_debugger)
    if not ok then vim.notify(tostring(err), vim.log.levels.WARN) end
    if saved and vim.v.exiting == vim.NIL then
      for _, tree in ipairs(saved) do
        ok, err = pcall(restore_tree, tree, not result.success)
        if not ok then vim.notify(tostring(err), vim.log.levels.WARN) end
      end
    end
  end
  return {
    prepare_autosave = prepare_autosave,
    close_explorers = close_explorers,
    close = close,
    complete = complete,
  }
end
