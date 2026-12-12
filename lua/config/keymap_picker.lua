local M = {}
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local mode_names = {
  n = "Normal",
  i = "Insert",
  c = "Command-line",
  x = "Visual",
  s = "Select",
  o = "Operator-pending",
  t = "Terminal",
  l = "Language (Lang-Arg)",
  v = "Visual/Select",
  ["!"] = "Insert/Command-line",
  [" "] = "Normal/Visual/Select/Operator-pending",
}

local function modes(mode)
  local names = {}
  for letter in mode:gmatch(".") do
    names[#names + 1] = mode_names[letter] or letter
  end
  return table.concat(names, "/")
end

local function plain(html)
  local entities = { lt = "<", gt = ">", amp = "&", nbsp = " " }
  return vim.trim(html:gsub("<[^>]+>", ""):gsub("&(%w+);", entities))
end

-- Use the same key cells and section headings as the shipped cheat sheet.
-- Prose, command-only rows and examples in the description are not bindings.
local previous_sheet, previous_entries
local function guide_entries()
  local ok, lines = pcall(vim.fn.readfile, root .. "/docs/cheatsheets/keymaps.html")
  local entries = {}
  if not ok then return entries end
  local sheet = table.concat(lines, " ")
  if sheet == previous_sheet then return previous_entries end
  for title, card in sheet:gmatch("<h2>(.-)</h2>(.-)</table>") do
    local section, group = plain((title:gsub("<span.*", ""))), ""
    for attrs, row in card:gmatch("<tr([^>]*)>(.-)</tr>") do
      if attrs:find('class="divider"', 1, true) then
        group = plain((row:gsub("<span.*", "")))
      else
        local keys, description = row:match("^%s*<td>(.-)</td>%s*<td>(.-)</td>%s*$")
        if keys and keys:find("<kbd") and not description:find("</td>", 1, true) then
          entries[#entries + 1] = {
            keys = plain(keys),
            desc = plain((description:gsub('<span class="note".*', ""))),
            context = group == "" and section or section .. " / " .. group,
          }
        end
      end
    end
  end
  previous_sheet, previous_entries = sheet, entries
  return entries
end

local function leader_alias(lhs, prefix, name)
  if prefix ~= "" and vim.startswith(lhs, prefix) then return name .. lhs:sub(#prefix + 1) end
end

local function entries_for_buffer()
  local entries, live, seen_elsewhere = {}, {}, {}
  local leader = vim.fn.keytrans(vim.g.mapleader or "\\")
  local localleader = vim.fn.keytrans(vim.g.maplocalleader or "\\")
  local seen_raw = {}
  local function add(map, other_scope)
    local desc = map.desc or map.rhs or "Lua callback"
    -- Same-filetype buffers often have identical local mappings. Skip exact
    -- repeats before formatting, then still collapse equivalent display labels.
    if other_scope then
      local raw = other_scope .. "\0" .. map.mode .. "\0" .. map.lhsraw .. "\0" .. desc
      if seen_raw[raw] then return end
      seen_raw[raw] = true
    end
    local lhs = vim.fn.keytrans(map.lhsraw)
    local alias = leader_alias(lhs, leader, "<leader>")
    local local_alias = leader_alias(lhs, localleader, "<localleader>")
    local keys = alias or local_alias or lhs
    -- Telescope prefixes native help labels in the actual map metadata.
    desc = desc:gsub("^telescope|", "")
    local scope = modes(map.mode) .. (other_scope or (map.buffer == 1 and " · buffer" or ""))
    if other_scope then
      local identity = table.concat({ scope, keys, desc }, "\0")
      if seen_elsewhere[identity] then return end
      seen_elsewhere[identity] = true
    end
    local entry = {
      value = map,
      elsewhere = other_scope ~= nil,
      display = "[" .. scope .. "]  " .. keys .. "  " .. desc,
      ordinal = table.concat({ keys, desc, scope, lhs, local_alias or "", map.rhs or "" }, " "),
    }
    entries[#entries + 1] = entry
    if not other_scope then live[keys .. "\0" .. desc:lower()] = entry end
  end

  for _, map in ipairs(vim.fn.maplist()) do
    add(map)
  end
  -- Query only locals in other loaded buffers. Reading the API directly keeps
  -- the cursor in place and avoids opening panels or triggering BufEnter.
  local source = vim.api.nvim_get_current_buf()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if buf ~= source and vim.api.nvim_buf_is_loaded(buf) then
      local ft = vim.bo[buf].filetype
      local scope = " · other " .. (ft ~= "" and ft .. " buffer" or "buffer " .. buf)
      for _, mode in ipairs({ "n", "x", "s", "o", "i", "c", "t", "l" }) do
        for _, map in ipairs(vim.api.nvim_buf_get_keymap(buf, mode)) do
          add(map, scope)
        end
      end
    end
  end
  for _, ref in ipairs(guide_entries()) do
    local info = ref.desc .. "  [" .. ref.context .. "]"
    -- Only fold identical actions into the live result. A local override
    -- can use the very same chord for an entirely different operation.
    local same = live[ref.keys .. "\0" .. ref.desc:lower()]
    if same then
      same.ordinal = same.ordinal .. " " .. ref.context
    else
      local keys = ref.keys:gsub("<(%w+)>", { leader = leader, localleader = localleader })
      entries[#entries + 1] = {
        display = "[Guide]  " .. ref.keys .. "  " .. info,
        ordinal = table.concat({ ref.keys, info, keys }, " "),
        value = ref,
      }
    end
  end
  return entries
end

-- Build the reference before opening its window so buffer-local maps describe
-- the invoking context, just as they do in the picker.
function M.help_lines()
  local lines = {}
  for _, entry in ipairs(entries_for_buffer()) do
    lines[#lines + 1] = entry.display:gsub("[\r\n]+", " ")
  end
  table.sort(lines)
  return lines
end

function M.open()
  local actions = require("telescope.actions")
  local state = require("telescope.actions.state")
  local win, buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
  local opts = {}
  require("telescope.pickers")
    .new(opts, {
      prompt_title = "Keymaps",
      results_title = "Shortcuts by mode and context",
      finder = require("telescope.finders").new_table({
        results = entries_for_buffer(),
        entry_maker = function(entry)
          return entry
        end,
      }),
      sorter = require("telescope.config").values.generic_sorter(opts),
      attach_mappings = function(prompt)
        actions.select_default:replace(function()
          local entry = state.get_selected_entry()
          if not entry then return end
          local map = entry.value
          actions.close(prompt)
          -- Closing the picker can change focus or trigger a remap. Replay only
          -- the Normal-mode action that still belongs to the source context.
          if
            not entry.elsewhere
            and map.mode
            and map.mode:find("[n ]")
            and vim.api.nvim_get_current_win() == win
            and vim.api.nvim_get_current_buf() == buf
          then
            local current = vim.fn.maparg(map.lhs, "n", false, true)
            if
              current.buffer == map.buffer
              and current.callback == map.callback
              and current.rhs == map.rhs
            then
              vim.api.nvim_feedkeys(map.lhsraw, "mt", false)
              return
            end
          end
          vim.notify(entry.display)
        end)
        return true
      end,
    })
    :find()
end

return M
