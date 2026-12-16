-- ScrollView draws the viewport, search matches and diagnostics. Keep its
-- native toggle as the single source of truth, including after a tab switch.
local api = vim.api

local function toggle()
  -- The first key can load the plugin before its zero-delay initialization.
  if vim.fn.exists(":ScrollViewToggle") == 0 then
    vim.g.scrollview_on_startup = not vim.g.scrollview_on_startup
  else
    vim.cmd.ScrollViewToggle()
  end
end

local function setup(_, opts)
  local view = require("scrollview")
  view.setup(opts)
  local util = require("config.util")
  local group = util.augroup("overview_scrollbar")

  -- ScrollView accepts filetype exclusions, whereas a large file and an
  -- ordinary file can share a filetype. Scope the exclusion to the active
  -- window, the only one we draw in. Never change the user's toggle here.
  local cached, idle_tick
  local function eligibility()
    local buf = api.nvim_get_current_buf()
    if buf ~= cached then
      cached, idle_tick = nil, nil
    end
    local exclude = util.is_tooling_buffer(buf) and opts.excluded_filetypes
      or { vim.bo[buf].filetype }
    if not vim.deep_equal(vim.g.scrollview_excluded_filetypes, exclude) then
      vim.g.scrollview_excluded_filetypes = exclude
      -- A panel can change buftype in place without entering a new window.
      view.refresh()
    end
  end
  eligibility()
  api.nvim_create_autocmd({ "BufEnter", "WinEnter", "BufReadPost", "FileType", "BufFilePost" }, {
    group = group,
    callback = eligibility,
  })
  api.nvim_create_autocmd("OptionSet", {
    group = group,
    pattern = "buftype",
    callback = eligibility,
  })

  -- The bundled contrib handler reads every tab on GitSignsUpdate. Use
  -- ScrollView's sign API to read only this file, without loading Gitsigns.
  local git = "gitsigns"
  view.register_sign_group(git)
  local function sign(kind, symbol, priority)
    return view.register_sign_spec({
      group = git,
      variant = kind,
      highlight = "GitSigns" .. kind,
      symbol = symbol,
      priority = priority,
    }).name
  end
  local names = {
    add = sign("Add", "+", 30),
    change = sign("Change", "~", 35),
    delete = sign("Delete", "-", 40),
  }
  view.set_sign_group_callback(git, function()
    local buf = api.nvim_get_current_buf()
    if buf == cached or #view.get_sign_eligible_windows() == 0 then return end
    local provider = package.loaded.gitsigns
    local hunks = provider and provider.get_hunks and provider.get_hunks(buf) or {}
    local lines = { add = {}, change = {}, delete = {} }
    for _, hunk in ipairs(hunks) do
      -- One mark per hunk. A deletion before the first line has start 0.
      table.insert(lines[hunk.type], math.max(1, hunk.added.start))
    end
    for kind, name in pairs(names) do
      vim.b[buf][name] = lines[kind]
    end
    cached = buf
  end)
  view.set_sign_group_state(git, true)

  local function invalidate()
    cached = nil
    if view.is_sign_group_active(git) then view.refresh() end
  end
  api.nvim_create_autocmd("User", {
    group = group,
    pattern = "GitSignsUpdate",
    callback = function(event)
      if event.data and event.data.buffer == api.nvim_get_current_buf() then invalidate() end
    end,
  })
  -- GitSignsUpdate can be absent if an edit moves but totals stay equal.
  -- Recheck after an edit settles. get_hunks builds patch text, so don't
  -- call it on every scroll, redraw or idle event.
  api.nvim_create_autocmd({ "CursorHold", "CursorHoldI" }, {
    group = group,
    callback = function()
      -- A redraw can read the old patch after changedtick advances but
      -- before the asynchronous diff finishes. Only idle checks own this tick.
      if cached and idle_tick ~= vim.b.changedtick and vim.b.gitsigns_status_dict then
        idle_tick = vim.b.changedtick
        invalidate()
      end
    end,
  })
end

return {
  "dstein64/nvim-scrollview",
  event = "UIEnter",
  keys = { { "<leader>wb", toggle, desc = "Toggle overview scrollbar" } },
  opts = {
    on_startup = require("config.settings").boolean("ui.scrollbar", true),
    current_only = true,
    excluded_filetypes = {},
    mode = "simple", -- physical lines, independent of folding and wrapping
    hide_on_text_intersect = true,
    hide_on_cursor_intersect = true,
    hide_on_float_intersect = true,
    -- Leave existing mouse actions and motion preferences alone.
    mouse_primary = vim.NIL,
    mouse_secondary = vim.NIL,
    hover = false,
    signs_on_startup = { "diagnostics", "search" },
    signs_max_per_row = 1,
    signs_scrollbar_overlap = "over",
    signs_show_in_folds = true,
    diagnostics_severities = { vim.diagnostic.severity.ERROR, vim.diagnostic.severity.WARN },
    diagnostics_error_symbol = "E",
    diagnostics_warn_symbol = "W",
    search_priority = 20,
    search_symbol = "=",
  },
  config = setup,
}
