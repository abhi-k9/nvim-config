-- Session saves temporarily hide debugger panels. Keep tab, visibility
-- and focus restoration here. DAP UI owns the split dimensions.
local M = {}

-- Keep version-specific dap-ui layout reads here. Use package.loaded so
-- saving an ordinary editing session never loads the debugger.
local function layouts()
  local windows = package.loaded["dapui.windows"]
  if type(windows) == "table" and type(windows.layouts) == "table" then return windows.layouts end
end

local function opened(layout)
  return type(layout.opened_wins) == "table" and layout.opened_wins or {}
end

function M.snapshot()
  local source = layouts()
  if not source then return end
  local saved = {
    source = source,
    ui = package.loaded.dapui,
    layouts = {},
    win = vim.api.nvim_get_current_win(),
  }
  for i, layout in ipairs(saved.source) do
    local ok, visible = pcall(function()
      return layout:is_open()
    end)
    if ok and visible then
      local tab = vim.api.nvim_get_current_tabpage()
      local wins = opened(layout)
      for index, win in ipairs(wins) do
        if vim.api.nvim_win_is_valid(win) then
          tab = vim.api.nvim_win_get_tabpage(win)
          if win == saved.win then saved.focus = { layout = layout, index = index } end
        end
      end
      saved.layouts[#saved.layouts + 1] = { layout = i, tab = tab }
    end
  end
  return saved
end

function M.reopen(saved, active)
  if not saved or #saved.layouts == 0 then return end
  local dapui = saved.ui
  -- Compact mode or setup() can give the same indices a different meaning
  -- while a save is in progress, even within the same debug session.
  local function owns_layouts()
    return active() and package.loaded.dapui == dapui and layouts() == saved.source
  end
  if not owns_layouts() or type(dapui.open) ~= "function" then return end
  local fallback = vim.api.nvim_get_current_win()
  -- Open inner layouts before their outer siblings to avoid rebuilding
  -- windows that we just restored in the same tab.
  for i = #saved.layouts, 1, -1 do
    if not owns_layouts() then break end
    local entry = saved.layouts[i]
    if vim.api.nvim_tabpage_is_valid(entry.tab) then
      pcall(function()
        vim.api.nvim_set_current_tabpage(entry.tab)
        -- TabEnter hooks can also change the focused debug session.
        if owns_layouts() then dapui.open({ layout = entry.layout, restore = true }) end
      end)
    end
  end
  -- A focused debugger split has a new window ID after open().
  local win = saved.win
  if saved.focus and owns_layouts() then
    win = opened(saved.focus.layout)[saved.focus.index] or win
  end
  if not vim.api.nvim_win_is_valid(win) then win = fallback end
  if vim.api.nvim_win_is_valid(win) then vim.api.nvim_set_current_win(win) end
end

return M
