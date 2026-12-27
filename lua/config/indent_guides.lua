-- blink.indent 2.3 discards its static guide cache on every changedtick.
-- Replacing the same overlay marks makes Neovim run Tree-sitter highlights
-- across the viewport, even when only one word changed.
local api = vim.api
local indent = require("blink.indent")
-- Only adapt the renderer Blink itself loaded. If it no longer exposes
-- this cache, leave the normal setup and drawing paths untouched.
local config = package.loaded["blink.indent.config"]
local static = package.loaded["blink.indent.static"]
if
  type(config) ~= "table"
  or type(static) ~= "table"
  or type(static.cache) ~= "table"
  or type(static.draw) ~= "function"
then
  return { setup = indent.setup }
end
local draw = static.draw
local previous

-- Equal indentation doesn't imply equal anchors. A line replacement can
-- move a mark, and disabling the guides clears the namespace entirely.
local function anchored(buf, ns, ids, range)
  local first, last = { range.start_line - 1, 0 }, { range.end_line - 1, -1 }
  local marks = api.nvim_buf_get_extmarks(buf, ns, first, last, {})
  if #marks ~= vim.tbl_count(ids) then return false end
  for _, mark in ipairs(marks) do
    if mark[3] ~= 0 or ids[mark[2] + 1] ~= mark[1] then return false end
  end
  return true
end

local function draw_static(win, buf, ns, levels, whitespace, range)
  local last = previous
  previous = nil
  -- Leave scrolling to Blink's existing incremental path. A folded window
  -- can span the entire file, so only compare a screenful plus Blink's
  -- one-line margin above and below it.
  if
    static.cache[buf] or range.end_line - range.start_line + 1 > api.nvim_win_get_height(win) + 2
  then
    return draw(win, buf, ns, levels, whitespace, range)
  end

  local wo, bo = vim.wo[win], vim.bo[buf]
  -- A forced redraw can follow a style change made in place. Snapshot
  -- just the inputs to the static renderer, including its short color list.
  local style = config.static
  local layout = {
    style = { style.char, style.whitespace_char, style.priority, { unpack(style.highlights) } },
    window = { win, buf, ns, wo.list, wo.listchars, wo.breakindent },
    tabs = { bo.shiftwidth, bo.tabstop, bo.vartabstop },
    range = range,
    levels = levels,
    whitespace = whitespace,
  }
  if
    last
    and vim.deep_equal(last.layout, layout)
    and anchored(buf, ns, last.entry.extmark_ids, range)
  then
    static.cache[buf] = last.entry
  end
  -- Blink still reconciles fold headers and draws the active scope itself.
  draw(win, buf, ns, levels, whitespace, range)
  local entry = static.cache[buf]
  if entry and type(entry.extmark_ids) == "table" and next(entry.extmark_ids) then
    previous = { buf = buf, layout = layout, entry = entry }
  end
end

-- Blink keys both render layers and the parser by buffer. Two views of
-- different rows repeatedly clear each other's guides, which also makes
-- Tree-sitter repaint both windows. Only split views need separate state.
local draw_guides = indent.draw
local parser = package.loaded["blink.indent.parser"]
local scope = package.loaded["blink.indent.scope"]
local views, free_namespaces = {}, {}

local function release(win)
  local view = views[win]
  if not view then return end
  if api.nvim_buf_is_loaded(view.buf) then
    for _, ns in ipairs(view.ids) do
      api.nvim_buf_clear_namespace(view.buf, ns, 0, -1)
    end
  end
  -- Namespace IDs live for the process. Rebind a cleared pair on the
  -- next split so opening and closing views cannot grow that set.
  table.insert(free_namespaces, view.ids)
  views[win] = nil
end

local function draw_view(win, buf, force)
  -- Blink re-enters indent.draw inside nvim_buf_call for other buffers.
  if buf ~= api.nvim_get_current_buf() then return draw_guides(win, buf, force) end
  local view = views[win]
  if view and view.buf ~= buf then
    release(win)
    view = nil
  end
  if #vim.fn.win_findbuf(buf) < 2 then
    if view then release(win) end
    return draw_guides(win, buf, force or view ~= nil)
  end

  local static_ns, scope_ns = config.static.ns, config.scope.ns
  if not view then
    if not indent.is_enabled({ bufnr = buf }) then return draw_guides(win, buf, force) end
    api.nvim_buf_clear_namespace(buf, static_ns, 0, -1)
    api.nvim_buf_clear_namespace(buf, scope_ns, 0, -1)
    local ids = table.remove(free_namespaces)
      or { api.nvim_create_namespace(""), api.nvim_create_namespace("") }
    for _, ns in ipairs(ids) do
      api.nvim__ns_set(ns, { wins = { win } })
    end
    view = { buf = buf, ids = ids }
    views[win] = view
  end
  -- Blink draws synchronously. Give it just this view's state and restore
  -- the shared namespace IDs even if rendering fails. Its private changedtick
  -- is shared, so every view must also check its own tick.
  local tick = vim.b[buf].changedtick
  local saved = previous
  config.static.ns, config.scope.ns = unpack(view.ids)
  parser.cache[buf], static.cache[buf], scope.cache[buf], previous =
    view.parser, view.static, view.scope, view.previous
  local ok, err = pcall(draw_guides, win, buf, force or view.tick ~= tick)
  config.static.ns, config.scope.ns = static_ns, scope_ns
  view.parser, view.static, view.scope, view.previous =
    parser.cache[buf], static.cache[buf], scope.cache[buf], previous
  parser.cache[buf], static.cache[buf], scope.cache[buf], previous = nil, nil, nil, saved
  if not ok then
    release(win)
    error(err)
  end
  view.tick = tick
end

local M = {}

function M.setup(opts)
  local group = require("config.util").augroup("indent_guides")
  previous = nil
  static.draw = draw_static
  api.nvim_create_autocmd("BufUnload", {
    group = group,
    callback = function(ev)
      for win, view in pairs(views) do
        if view.buf == ev.buf then release(win) end
      end
      if previous and ev.buf == previous.buf then previous = nil end
    end,
  })
  if
    api.nvim__ns_set
    and type(draw_guides) == "function"
    and type(indent.is_enabled) == "function"
    and type(parser) == "table"
    and type(parser.cache) == "table"
    and type(scope) == "table"
    and type(scope.cache) == "table"
  then
    indent.draw = draw_view
    api.nvim_create_autocmd("WinClosed", {
      group = group,
      callback = function(ev)
        release(tonumber(ev.match))
      end,
    })
  end
  indent.setup(opts)
end

return M
