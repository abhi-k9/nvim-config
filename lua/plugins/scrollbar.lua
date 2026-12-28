-- ScrollView owns the viewport, search and diagnostics. Keep its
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

-- Neovim owns the last change mark, including after undo and a write.
local function latest_change(enabled)
  local view = require("scrollview")
  local sign = "latestchange"
  view.register_sign_group(sign)
  local name = view.register_sign_spec({
    group = sign,
    highlight = "ScrollViewLatestChange",
    priority = vim.g.scrollview_latestchange_priority,
    symbol = vim.g.scrollview_latestchange_symbol,
  }).name
  view.set_sign_group_state(sign, enabled)
  view.set_sign_group_callback(sign, function()
    for _, win in ipairs(view.get_sign_eligible_windows()) do
      local buf = api.nvim_win_get_buf(win)
      local line = api.nvim_buf_get_mark(buf, ".")[1]
      vim.b[buf][name] = line > 0 and { line } or {}
    end
  end)

  -- Esc can leave Insert without TextChangedI. Keep one listener and reset
  -- on entry too, since Ctrl-C can skip InsertLeave.
  local first_change = false
  api.nvim_create_autocmd({ "InsertEnter", "TextChangedI", "InsertLeave" }, {
    group = require("config.util").augroup("overview_latestchange"),
    callback = function(ev)
      if ev.event == "InsertEnter" then
        first_change = view.is_sign_group_active(sign)
        return
      end
      if ev.event == "TextChangedI" and not first_change then return end
      first_change = false
      if view.is_sign_group_active(sign) then view.refresh() end
    end,
  })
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

local function wrote_buffer(ev)
  -- :write {copy} can leave 'modified' false when the buffer was clean.
  -- Compare the actual write destination without resolving symlink aliases.
  if vim.bo[ev.buf].modified then return false end
  local name = api.nvim_buf_get_name(ev.buf)
  if ev.match == name then return true end
  return vim.fn.has("win32") == 1
    and name:gsub("\\", "/"):lower() == ev.match:gsub("\\", "/"):lower()
end

-- During startup keep only the comparison source per buffer. UIEnter
-- replaces this listener with the same policy and a live snapshot handler.
local startup = {}
local function observe_files(group, update)
  local previous_name = {}
  api.nvim_create_autocmd(
    { "BufReadPost", "BufNewFile", "BufWritePost", "BufFilePre", "BufFilePost", "BufUnload" },
    {
      group = group,
      callback = function(ev)
        local buf, event = ev.buf, ev.event
        if event == "BufFilePre" then
          -- :saveas can rename two buffers. Pair each with its own old name.
          previous_name[buf] = ev.match
        elseif event == "BufFilePost" then
          local previous = previous_name[buf]
          previous_name[buf] = nil
          -- :file % emits both events without changing the comparison.
          if previous ~= ev.match then update(buf, previous == "" and "empty" or nil) end
        elseif event == "BufUnload" then
          previous_name[buf] = nil
          update(buf, nil)
        elseif event == "BufNewFile" then
          update(buf, "empty")
        elseif event == "BufReadPost" or wrote_buffer(ev) then
          update(buf, "text")
        end
      end,
    }
  )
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
  local function remember(buf, source)
    forget(buf)
    if
      not source
      or vim.b[buf].gitsigns_status_dict
      or vim.bo[buf].binary
      or not util.is_file_buffer(buf)
      or vim.b[buf].big_file
    then
      return
    end
    -- ScrollView sets its defaults on a zero-delay timer, after the
    -- UIEnter scan below. Bound those first snapshots too.
    local lines = vim.g.scrollview_line_limit or 20000
    local bytes = vim.g.scrollview_byte_limit or 1000000
    local count = api.nvim_buf_line_count(buf)
    if lines >= 0 and count > lines then return end
    if bytes >= 0 and api.nvim_buf_get_offset(buf, count) > bytes then return end
    if source == "empty" then
      -- :edit on a dangling symlink also fires BufNewFile. Both naming
      -- paths need a missing directory entry, checked once outside redraw.
      local path = api.nvim_buf_get_name(buf)
      -- :file keeps a file URI verbatim. It is not a native path for lstat.
      if path:match("^file://") then return end
      local _, _, code = vim.uv.fs_lstat(path)
      if code ~= "ENOENT" then return end
    end
    saved[buf] = { text = source == "empty" and "" or buffer_text(buf) }
    -- :file can follow the edit, with no TextChanged event left to redraw it.
    if source == "empty" and vim.bo[buf].modified and buf == api.nvim_get_current_buf() then
      view.refresh()
    end
  end

  -- The UI can attach after a read or rename. A new file still has a
  -- known empty baseline, but a pre-existing edit is not a disk snapshot.
  observe_files(group, remember)
  for buf, source in pairs(startup) do
    if api.nvim_buf_is_loaded(buf) and (source == "empty" or not vim.bo[buf].modified) then
      remember(buf, source)
    end
  end
  startup = {}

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

  -- ScrollView initializes even disabled groups on a zero-delay timer. Supply
  -- just this sign before its deferred require, preserving the group name,
  -- options and toggle commands without installing its per-entry listeners.
  local module = "scrollview.signs.latestchange"
  if not package.loaded[module] and not package.preload[module] then
    package.preload[module] = function()
      package.preload[module] = nil
      return { init = latest_change }
    end
  end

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
  -- bufload() and nvim_buf_call() can temporarily make a hidden buffer
  -- current without a matching BufEnter when the visible window returns.
  -- Decide once after the event stack unwinds, using the actual focus.
  local pending = false
  local function update_eligibility()
    if pending then return end
    pending = true
    vim.schedule(function()
      pending = false
      eligibility()
    end)
  end
  api.nvim_create_autocmd({ "BufEnter", "WinEnter", "BufReadPost", "FileType", "BufFilePost" }, {
    group = group,
    callback = update_eligibility,
  })
  api.nvim_create_autocmd("OptionSet", {
    group = group,
    pattern = "buftype",
    callback = update_eligibility,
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
    observe_files(require("config.util").augroup("overview_scrollbar"), function(buf, source)
      startup[buf] = source
    end)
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
