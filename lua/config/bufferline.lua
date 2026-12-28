-- Bufferline supplies the visible order and pin state. config.util handles
-- the actual buffer deletion. Check every pin before closing anything so
-- an unavailable or incomplete plugin response leaves all buffers intact.
local M = {}

function M.unpinned_buffers()
  local ok, result = pcall(function()
    local line = require("bufferline")
    assert(type(line.get_elements) == "function", "buffer list API unavailable")
    assert(type(line.is_pinned) == "function", "pin inspection API unavailable")
    local snapshot = line.get_elements({ refresh = true })
    assert(type(snapshot) == "table" and snapshot.mode == "buffers", "not in buffer mode")
    assert(
      type(snapshot.elements) == "table" and vim.islist(snapshot.elements),
      "invalid buffer list"
    )
    local buffers, seen = {}, {}
    for _, element in ipairs(snapshot.elements) do
      assert(
        type(element) == "table"
          and type(element.id) == "number"
          and element.id > 0
          and element.id % 1 == 0,
        "invalid buffer entry"
      )
      local buf = element.id
      -- Scope changes buflisted when switching tabs. Recheck the flag
      -- because Bufferline's last redraw can still show the previous tab.
      if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted then
        local pinned = line.is_pinned(buf)
        assert(type(pinned) == "boolean", "unknown pin state")
        if not pinned and not seen[buf] then
          buffers[#buffers + 1], seen[buf] = buf, true
        end
      end
    end
    return buffers
  end)
  if ok then return result end
  return nil, tostring(result)
end

function M.close_buffer(buf)
  local util = require("config.util")
  util.notify_undeleted(buf, util.delete_buffer_keep_windows(buf))
end

-- A tabline click can arrive while a sidebar or a floating preview has
-- focus. Keep those windows intact, including previews with bufhidden=wipe.
function M.open(buf, split)
  local api = vim.api
  local tab = api.nvim_get_current_tabpage()
  local function editor(win)
    return api.nvim_win_get_config(win).relative == ""
      and not vim.wo[win].winfixbuf
      and vim.bo[api.nvim_win_get_buf(win)].buftype == ""
  end
  local function valid()
    return api.nvim_get_current_tabpage() == tab
      and api.nvim_buf_is_valid(buf)
      and vim.bo[buf].buflisted
  end
  if not valid() then return false end
  local win = api.nvim_get_current_win()
  if not editor(win) then
    for _, candidate in ipairs(api.nvim_tabpage_list_wins(tab)) do
      if editor(candidate) then
        win = candidate
        local previous = api.nvim_win_get_buf(win)
        api.nvim_set_current_win(win)
        -- A WinEnter hook may have put other work in the chosen split.
        if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= previous then
          return false
        end
        break
      end
    end
  end
  -- A WinEnter hook can change the target, close a window or leave the tab.
  if not valid() or api.nvim_get_current_win() ~= win then return false end
  if split or not editor(win) then
    local modifier = split == "vertical" and "vertical " or ""
    if not editor(win) then modifier = "botright " .. modifier end
    vim.cmd(modifier .. "sbuffer " .. buf)
  else
    api.nvim_set_current_buf(buf)
  end
  return valid() and api.nvim_get_current_buf() == buf
end

function M.close_unpinned()
  local buffers, err = M.unpinned_buffers()
  if not buffers then
    vim.notify("Close unpinned cancelled: " .. err, vim.log.levels.WARN)
    return
  end
  -- Batch the default close action to update each affected window once.
  -- If local settings replace or disable it, let Bufferline apply that choice.
  local config = require("bufferline.config")
  local options = config.get().options
  if options.close_command == M.close_buffer then
    local util = require("config.util")
    util.notify_bulk_result(util.delete_buffers_keep_windows(buffers))
    return
  end
  local line, tab = require("bufferline"), vim.api.nvim_get_current_tabpage()
  for _, buf in ipairs(buffers) do
    if tab ~= vim.api.nvim_get_current_tabpage() or config.get().options ~= options then break end
    if line.is_pinned(buf) == false and line.close(buf) == false then break end
  end
end

return M
