-- ScrollView owns the viewport, search, diagnostics and latest edit. Keep its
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

-- Both comparisons use the same symbols, with one mark per hunk. Keep
-- independent groups so disabling Git marks never changes the comparison.
local function change_signs(view, group)
  view.register_sign_group(group)
  local function sign(kind, symbol, priority, color)
    return view.register_sign_spec({
      group = group,
      variant = kind,
      highlight = group == "gitsigns" and "GitSigns" .. kind or color,
      symbol = symbol,
      priority = priority,
    }).name
  end
  local names = {
    add = sign("Add", "+", 30, "DiagnosticOk"),
    change = sign("Change", "~", 35, "DiagnosticWarn"),
    delete = sign("Delete", "-", 40, "DiagnosticError"),
  }
  view.set_sign_group_state(group, true)
  return function(buf, lines)
    for kind, name in pairs(names) do
      vim.b[buf][name] = lines and lines[kind] or nil
    end
  end
end

local function buffer_text(buf)
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  if #lines == 1 and lines[1] == "" then return "" end
  -- Terminate the last line too, so appending doesn't mark it as changed.
  return table.concat(lines, "\n") .. "\n"
end

local function track_saved(view, group, util)
  local publish = change_signs(view, "saved")
  local saved = {}

  local function forget(buf)
    local base = saved[buf]
    saved[buf] = nil
    if not base or not base.tick then return end
    publish(buf, nil)
    if buf == api.nvim_get_current_buf() and view.is_sign_group_active("saved") then
      view.refresh()
    end
  end

  -- Capture Neovim's decoded lines. Rereading the path on an edit would
  -- include external writes and could compare different encodings.
  local function remember(buf, event)
    forget(buf)
    if
      vim.b[buf].gitsigns_status_dict
      or vim.bo[buf].binary
      or not util.is_file_buffer(buf)
      or vim.b[buf].big_file
    then
      return
    end
    local count = api.nvim_buf_line_count(buf)
    local lines, bytes = vim.g.scrollview_line_limit, vim.g.scrollview_byte_limit
    if lines and lines >= 0 and count > lines then return end
    if bytes and bytes >= 0 and api.nvim_buf_get_offset(buf, count) > bytes then return end
    local naming = event == "BufFilePost"
    if naming then
      -- Only ENOENT establishes an empty file. lstat sees even a dangling
      -- symlink. Never probe the filesystem from a redraw callback.
      local path = api.nvim_buf_get_name(buf)
      -- :file keeps a file URI verbatim. It is not a native path for lstat.
      if path:match("^file://") then return end
      local _, _, code = vim.uv.fs_lstat(path)
      if code ~= "ENOENT" then return end
    end
    saved[buf] = { text = (naming or event == "BufNewFile") and "" or buffer_text(buf) }
    -- :file can follow the edit, with no TextChanged event left to redraw it.
    if naming and vim.bo[buf].modified and buf == api.nvim_get_current_buf() then view.refresh() end
  end

  api.nvim_create_autocmd({ "BufReadPost", "BufNewFile", "BufWritePost" }, {
    group = group,
    callback = function(ev)
      -- :write {copy} leaves the original file's edits outstanding.
      if ev.event == "BufWritePost" and vim.bo[ev.buf].modified then return end
      remember(ev.buf, ev.event)
    end,
  })
  -- :enew followed by :file skips BufNewFile. Pair the events per buffer
  -- because :saveas also changes the name of the alternate buffer.
  local unnamed = {}
  api.nvim_create_autocmd("BufFilePre", {
    group = group,
    callback = function(ev)
      unnamed[ev.buf] = ev.match == "" or nil
    end,
  })
  api.nvim_create_autocmd({ "BufUnload", "BufFilePost" }, {
    group = group,
    callback = function(ev)
      local first_name = unnamed[ev.buf]
      unnamed[ev.buf] = nil
      if ev.event == "BufFilePost" and first_name then
        remember(ev.buf, ev.event)
      else
        forget(ev.buf)
      end
    end,
  })
  -- UIEnter can follow startup reads (including other splits). Never
  -- mistake a draft that predates the UI for saved text.
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) and not vim.bo[buf].modified then remember(buf) end
  end

  -- ScrollView refreshes on every keystroke to avoid covering text. Diff
  -- only once the user pauses or leaves Insert/Replace mode.
  api.nvim_create_autocmd({ "CursorHoldI", "InsertLeave" }, {
    group = group,
    callback = function(ev)
      local base = saved[ev.buf]
      if base and base.tick ~= vim.b.changedtick and view.is_sign_group_active("saved") then
        base.ready = vim.b.changedtick
        view.refresh()
      end
    end,
  })
  view.set_sign_group_callback("saved", function()
    local current = api.nvim_get_current_buf()
    local base = saved[current]
    if not base then return end
    if not vim.bo.modified then
      if base.tick then publish(current, nil) end
      base.tick = nil
      return
    end
    local tick = vim.b.changedtick
    if base.tick == tick or (base.ready ~= tick and vim.fn.mode():match("^[iR]")) then return end
    if #view.get_sign_eligible_windows() == 0 then return end
    local lines = { add = {}, change = {}, delete = {} }
    vim.text.diff(base.text, buffer_text(current), {
      on_hunk = function(_, removed, start, added)
        local kind = removed == 0 and "add" or added == 0 and "delete" or "change"
        table.insert(lines[kind], math.max(1, start))
      end,
    })
    publish(current, lines)
    base.tick = tick
  end)
  return forget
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
  local publish = change_signs(view, git)
  local forget_saved = track_saved(view, group, util)
  view.set_sign_group_callback(git, function()
    local buf = api.nvim_get_current_buf()
    if buf == cached or #view.get_sign_eligible_windows() == 0 then return end
    local provider = vim.b[buf].gitsigns_status_dict and package.loaded.gitsigns
    local hunks = provider and provider.get_hunks and provider.get_hunks(buf) or {}
    local lines = { add = {}, change = {}, delete = {} }
    for _, hunk in ipairs(hunks) do
      -- One mark per hunk. A deletion before the first line has start 0.
      table.insert(lines[hunk.type], math.max(1, hunk.added.start))
    end
    publish(buf, lines)
    cached = buf
  end)

  local function invalidate()
    cached = nil
    if view.is_sign_group_active(git) then view.refresh() end
  end
  api.nvim_create_autocmd("User", {
    group = group,
    pattern = "GitSignsUpdate",
    callback = function(event)
      -- Gitsigns discovers the repository asynchronously. Release even a
      -- hidden buffer's snapshot as soon as Git takes ownership.
      local buf = event.data and event.data.buffer
      if buf then forget_saved(buf) end
      if buf == api.nvim_get_current_buf() then invalidate() end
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
  init = function()
    -- Supply the theme link before ScrollView installs its default.
    api.nvim_set_hl(0, "ScrollViewLatestChange", { link = "DiagnosticInfo", default = true })
  end,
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
    signs_on_startup = { "diagnostics", "search", "latestchange" },
    latestchange_symbol = "*",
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
