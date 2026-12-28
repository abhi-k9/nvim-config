-- AutoSession calls these hooks around :mksession. Close runtime panels
-- before writing the layout, then restore eligible panels on completion.
-- The factory below keeps snapshots private to one AutoSession setup.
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

-- AutoSession handles modified buffers, terminals and readable files.
-- Keep the panels until our save hooks snapshot them. Diffview shares
-- filetypes and buftypes with unrelated panes, so match its URI instead.
local function preserve_window(_, buf)
  local ft = vim.bo[buf].filetype
  return ft == "neo-tree"
    or dap_filetypes[ft]
    or vim.startswith(api.nvim_buf_get_name(buf), "diffview://")
end

-- Closing the last split would destroy this tab before Scope can save
-- its files. Check membership before nvim_win_call changes the active tab.
local function keep_editor(tree)
  if tree.position ~= "left" and tree.position ~= "right" then return end
  local layout = vim.fn.winlayout(api.nvim_tabpage_get_number(tree.tab))
  if layout[1] ~= "leaf" or layout[2] ~= tree.win then return end
  local last = vim.w[tree.win].session_last_file
  -- Without a recorded editor there is no selection to override. Only
  -- fall back to a tab member if closing the tree could remove a tab.
  if not last and #api.nvim_list_tabpages() == 1 then return end
  local scope = package.loaded.scope
  local group = scope and scope.buffers and scope.buffers(tree.tab)
  local function usable(buf)
    return buf and api.nvim_buf_is_loaded(buf) and require("config.util").is_file_buffer(buf)
  end
  if group then
    if not usable(last) or not vim.tbl_contains(group, last) then
      last = vim.iter(group):find(usable)
    end
  elseif not usable(last) or not vim.bo[last].buflisted then
    return
  end
  if not last then return end
  tree.file = last
  tree.tick = api.nvim_buf_get_changedtick(last)
  tree.editor =
    api.nvim_open_win(last, false, { split = "right", win = tree.win, noautocmd = true })
end

-- Neo-tree's close command acts on one tab at a time. Run it in each tab
-- with an open tree so :mksession cannot save empty explorer windows.
local function close_trees(trees)
  local command = package.loaded["neo-tree.command"]
  if not command then return end
  local active = api.nvim_get_current_tabpage()
  for _, tab in ipairs(api.nvim_list_tabpages()) do
    vim.t[tab].session_sidebar = nil
    local first = #trees + 1
    local selected = api.nvim_tabpage_get_win(tab)
    for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
      local buf = api.nvim_win_get_buf(win)
      local source = vim.b[buf].neo_tree_source
      if source and vim.bo[buf].filetype == "neo-tree" then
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
    if #trees >= first then
      for i = first, #trees do
        keep_editor(trees[i])
      end
      local ok, err = pcall(api.nvim_win_call, selected, function()
        command.execute({ action = "close" })
      end)
      if not ok then vim.notify(tostring(err), vim.log.levels.WARN) end
      -- A tree opened in the current window borrows that split. Remember the
      -- buffer it leaves behind so restore_tree can detect later user changes.
      for i = first, #trees do
        local tree = trees[i]
        if tree.position == "current" and api.nvim_win_is_valid(tree.win) then
          tree.fallback = api.nvim_win_get_buf(tree.win)
          tree.tick = api.nvim_buf_get_changedtick(tree.fallback)
          tree.name = api.nvim_buf_get_name(tree.fallback)
        end
      end
    end
  end
end

local function restore_tree(tree, failed)
  -- Leave the active tab's explorer closed after a successful save.
  -- Reopen it if the save failed.
  if tree.active and not failed then return end
  if not api.nvim_tabpage_is_valid(tree.tab) then return end
  local command = package.loaded["neo-tree.command"]
  if not command then return end
  local win = api.nvim_tabpage_get_win(tree.tab)
  if tree.position == "current" then
    win = tree.win
    if
      not api.nvim_win_is_valid(win)
      or api.nvim_win_get_tabpage(win) ~= tree.tab
      or api.nvim_win_get_buf(win) ~= tree.fallback
      or api.nvim_buf_get_changedtick(tree.fallback) ~= tree.tick
      or api.nvim_buf_get_name(tree.fallback) ~= tree.name
    then
      return
    end
    if vim.bo[tree.fallback].filetype == "neo-tree" then return end
  else
    -- Sidebars belong to the tab. A hook may already have reopened one.
    -- Current-position trees are independent even with the same source.
    for _, other in ipairs(api.nvim_tabpage_list_wins(tree.tab)) do
      local b = vim.b[api.nvim_win_get_buf(other)]
      if
        b.neo_tree_position ~= "current"
        and (b.neo_tree_position == tree.position or b.neo_tree_source == tree.source)
      then
        return
      end
    end
  end
  local function show()
    command.execute({
      source = tree.source,
      position = tree.position,
      reveal = false,
      action = tree.focused and "focus" or "show",
    })
  end
  if win == api.nvim_get_current_win() then
    show()
  else
    api.nvim_win_call(win, show)
  end
  -- Neo-tree can defer opening the sidebar while an earlier navigation
  -- completes. Hand the split back only when the tree has actually rendered.
  if tree.editor then vim.t[tree.tab].session_sidebar = tree end
end

return function()
  -- When the last file window closes before the sidebar, closing the
  -- tree at exit can pick the first listed buffer. Remember the file
  -- on that sidebar only, without changing the live editor or its jumps.
  api.nvim_create_autocmd("WinClosed", {
    group = require("config.util").augroup("session_last_file"),
    callback = function(ev)
      if not package.loaded["neo-tree.command"] then return end
      local win = tonumber(ev.match)
      if not win or not api.nvim_win_is_valid(win) then return end
      local other = require("config.session").only_sidebar(win)
      if other then
        local buf = api.nvim_win_get_buf(win)
        vim.w[other].session_last_file = require("config.util").is_file_buffer(buf) and buf or nil
      end
    end,
  })
  local trees
  local function close_explorers()
    trees = {}
    close_trees(trees)
  end

  -- DAP UI owns the snapshot. Keep its one-use callback only until
  -- AutoSession decides whether this editor can recover the panels.
  local pending
  local function close()
    -- An unused debugger must stay unloaded during save/quit.
    local dapui, dap = package.loaded.dapui, package.loaded.dap
    local quitting = vim.v.exiting ~= vim.NIL
    local session = quitting and active_debug_session()
    pending = nil
    if type(dapui) == "table" then
      if not quitting and type(dapui.suspend) == "function" then
        local ok, resume = pcall(dapui.suspend)
        if ok then
          pending = resume
        else
          vim.notify(tostring(resume), vim.log.levels.WARN)
        end
      elseif type(dapui.close) == "function" then
        -- On exit or with an older plugin, just close the splits.
        pcall(dapui.close)
      end
    end
    local function is_dap_buf(buf)
      -- Check buftype first. A real file could have "[dap-" in its name.
      if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype == "" then return false end
      local name = vim.api.nvim_buf_get_name(buf)
      return dap_filetypes[vim.bo[buf].filetype] or name:match("%[dap%-") or name:match("%[dap_")
    end
    if quitting then
      -- Stopping the debuggee is asynchronous. Wipe its runtime buffers
      -- now so :mksession cannot record a terminal that will disappear.
      if session then pcall(dap.terminate) end
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if is_dap_buf(buf) then pcall(vim.api.nvim_buf_delete, buf, { force = true }) end
      end
    else
      -- Keep the program running during a manual save or session switch.
      -- Closing the windows keeps these unlisted buffers out of :mksession.
      -- The completion hook restores the UI even if a save fails or is vetoed.
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        -- Closing one panel can synchronously close another via WinClosed.
        if vim.api.nvim_win_is_valid(win) and is_dap_buf(vim.api.nvim_win_get_buf(win)) then
          pcall(vim.api.nvim_win_close, win, true)
        end
      end
    end
  end

  -- The layout may already be on disk when a companion file fails.
  -- Restore the UI on any failure. AutoSession handles file recovery.
  local function complete(result)
    local saved, resume = trees, pending
    trees, pending = nil, nil
    local restarting = result.is_restart and result.success
    local function recover()
      if vim.v.exiting ~= vim.NIL or vim.v.exitreason == "restart!" then return end
      if resume then
        local ok, err = pcall(resume)
        if not ok then vim.notify(tostring(err), vim.log.levels.WARN) end
      end
      for _, tree in ipairs(saved or {}) do
        local ok, err = pcall(restore_tree, tree, restarting or not result.success)
        if not ok then vim.notify(tostring(err), vim.log.levels.WARN) end
      end
    end
    -- A successful restart save runs before Neovim starts quitting. Only
    -- recover its panels if control returns to this editor (e.g. a refusal).
    if restarting then
      vim.schedule(recover)
    else
      recover()
    end
  end
  return {
    preserve_window = preserve_window,
    close_explorers = close_explorers,
    close = close,
    complete = complete,
  }
end
