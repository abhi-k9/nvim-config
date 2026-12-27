-- Session saves temporarily hide debugger panels. snapshot() and reopen()
-- remember which tabs and panels to restore. attach() wraps UI operations
-- to protect fixed-width columns when Neovim resizes neighboring splits.
local M = {}
local owners = setmetatable({}, { __mode = "k" })

-- Keep version-specific dap-ui layout reads here. Use package.loaded so
-- saving an ordinary editing session never loads the debugger.
local function layouts()
  local windows = package.loaded["dapui.windows"]
  if type(windows) == "table" and type(windows.layouts) == "table" then return windows.layouts end
end

local function opened(layout)
  return type(layout.opened_wins) == "table" and layout.opened_wins or {}
end

local function panel_windows()
  local result = {}
  -- Custom panels can use any filetype. Identify them by window ID.
  for _, layout in ipairs(layouts() or {}) do
    for _, win in pairs(opened(layout)) do
      result[win] = true
    end
  end
  return result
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
  -- Opening a higher-index layout makes dapui rebuild lower ones in
  -- the current tab. Restore in reverse order to preserve their tabs.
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

local function without_panels(node, panels)
  if node[1] == "leaf" then return not panels[node[2]] and node or nil end
  local children = {}
  for _, child in ipairs(node[2]) do
    local remaining = without_panels(child, panels)
    if remaining then children[#children + 1] = remaining end
  end
  if #children == 1 then return children[1] end
  if #children > 1 then return { node[1], children } end
end

local function fixed(node)
  if node[1] == "leaf" then return vim.wo[node[2]].winfixwidth, true end
  local single_column = node[1] == "col"
  for _, child in ipairs(node[2]) do
    local child_fixed, child_column = fixed(child)
    if not child_fixed then return false end
    single_column = single_column and child_column
  end
  return true, single_column
end

local function capture(node, widths, column)
  if node[1] == "leaf" then
    if column then
      local win = node[2]
      widths[win] = {
        buf = vim.api.nvim_win_get_buf(win),
        tab = vim.api.nvim_win_get_tabpage(win),
        width = vim.api.nvim_win_get_width(win),
      }
    end
    return
  end
  for _, child in ipairs(node[2]) do
    if column or node[1] == "col" then
      capture(child, widths, column)
    else
      -- Only siblings in a row compete for width. Once a fixed column is
      -- identified, its stacked leaves can be captured without probing again.
      local child_fixed, child_column = fixed(child)
      -- Leave compound fixed grids to Neovim to avoid conflicting leaf widths.
      if child_fixed then
        if child_column then capture(child, widths, true) end
      else
        capture(child, widths, false)
      end
    end
  end
end

local function columns()
  local widths, panels = {}, panel_windows()
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    local layout = without_panels(vim.fn.winlayout(vim.api.nvim_tabpage_get_number(tab)), panels)
    -- A horizontal panel sharing its width with a flexible editor is not an
    -- independent fixed column. Floats/external windows are absent from winlayout.
    if layout then capture(layout, widths, false) end
  end
  return widths
end

local function restore(widths)
  local panels = panel_windows()
  for win, saved in pairs(widths) do
    if
      vim.api.nvim_win_is_valid(win)
      and not panels[win]
      and vim.api.nvim_win_get_buf(win) == saved.buf
      and vim.api.nvim_win_get_tabpage(win) == saved.tab
      and vim.wo[win].winfixwidth
      and vim.api.nvim_win_get_width(win) ~= saved.width
    then
      -- Neovim clamps requests when the available space cannot fit every column.
      local config = vim.api.nvim_win_get_config(win)
      if config.relative == "" and not config.external then
        pcall(vim.api.nvim_win_resize, win, saved.width, -1)
      end
    end
  end
end

function M.attach(ui)
  if owners[ui] then return end
  for _, name in ipairs({ "open", "close", "toggle" }) do
    local original = ui[name]
    if type(original) == "function" then
      local wrapper = function(...)
        local widths = columns()
        local result = vim.F.pack_len(pcall(original, ...))
        restore(widths)
        if not result[1] then error(result[2], 0) end
        return unpack(result, 2, result.n)
      end
      ui[name] = wrapper
    end
  end
  -- Repeated setup must not stack wrappers or replace a later user override.
  owners[ui] = true
end

return M
