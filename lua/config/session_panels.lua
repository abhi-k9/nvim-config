-- One pair of hooks per plugin setup. A later setup must not inherit a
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

return function()
  -- Only layouts that a mid-session save actually closed are reopened.
  local reopen_dapui_after_save
  local function close()
    -- An unused debugger must stay unloaded during save/quit.
    local dapui, dap = package.loaded.dapui, package.loaded.dap
    local ok_ui = type(dapui) == "table" and type(dapui.close) == "function"
    local session = active_debug_session()
    local quitting = vim.v.exiting ~= vim.NIL
    reopen_dapui_after_save = nil
    if ok_ui and not quitting then
      -- There is no public visibility getter. Guard the pinned layout
      -- state and use public open({layout=...}) to restore the exact
      -- subset, including post-mortem panels with no active session.
      local windows = package.loaded["dapui.windows"]
      local layouts = type(windows) == "table" and windows.layouts
      local opened = {}
      for i, layout in ipairs(type(layouts) == "table" and layouts or {}) do
        local ok, visible = pcall(function()
          return layout:is_open()
        end)
        if ok and visible then
          local tab = vim.api.nvim_get_current_tabpage()
          local wins = type(layout.opened_wins) == "table" and layout.opened_wins or {}
          for _, win in ipairs(wins) do
            if vim.api.nvim_win_is_valid(win) then
              tab = vim.api.nvim_win_get_tabpage(win)
              break
            end
          end
          opened[#opened + 1] = { layout = i, tab = tab }
        end
      end
      reopen_dapui_after_save = { layouts = opened, session = session }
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
      -- (post_save_cmds).
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        -- Closing one panel can synchronously close another via WinClosed.
        if vim.api.nvim_win_is_valid(win) and is_dap_buf(vim.api.nvim_win_get_buf(win)) then
          pcall(vim.api.nvim_win_close, win, true)
        end
      end
    end
  end
  local function reopen()
    local saved = reopen_dapui_after_save
    reopen_dapui_after_save = nil
    if not saved then return end
    local dapui = package.loaded.dapui
    if type(dapui) ~= "table" or type(dapui.open) ~= "function" then return end
    local previous_win = vim.api.nvim_get_current_win()
    -- Opening a higher-index layout makes dapui rebuild lower ones in
    -- the current tab. Restore in reverse order to preserve their tabs.
    for i = #saved.layouts, 1, -1 do
      if active_debug_session() ~= saved.session then break end
      local entry = saved.layouts[i]
      if vim.api.nvim_tabpage_is_valid(entry.tab) then
        pcall(function()
          vim.api.nvim_set_current_tabpage(entry.tab)
          -- TabEnter hooks can also change the focused debug session.
          if active_debug_session() == saved.session then dapui.open({ layout = entry.layout }) end
        end)
      end
    end
    if vim.api.nvim_win_is_valid(previous_win) then vim.api.nvim_set_current_win(previous_win) end
  end
  return { close = close, reopen = reopen }
end
