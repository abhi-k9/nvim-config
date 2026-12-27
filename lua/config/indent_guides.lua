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

local M = {}

function M.setup(opts)
  previous = nil
  static.draw = draw_static
  api.nvim_create_autocmd("BufUnload", {
    group = require("config.util").augroup("indent_guides"),
    callback = function(ev)
      if previous and ev.buf == previous.buf then previous = nil end
    end,
  })
  indent.setup(opts)
end

return M
