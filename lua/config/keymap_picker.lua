-- Combine live mappings with the searchable guide built by
-- scripts/keymap-index.py. Only a live action in the original context
-- can run. Entries from the guide or other buffers are for reference.
local owner = require("config.mapping_owner")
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
  if mode_names[mode] then return mode_names[mode] end
  local names = {}
  for letter in mode:gmatch(".") do
    names[#names + 1] = mode_names[letter] or letter
  end
  return table.concat(names, "/")
end

-- The printed guide is indexed at development time. Keep live mappings
-- available even if a partial installation is missing the generated file.
local indexed
local function guide_entries()
  if indexed then return indexed end
  local ok, entries = pcall(function()
    local rows = vim.fn.readfile(root .. "/docs/cheatsheets/keymaps.json")
    return vim.json.decode(table.concat(rows, "\n"))
  end)
  if not ok or not vim.islist(entries) then return {} end
  for _, entry in ipairs(entries) do
    if
      type(entry) ~= "table"
      or type(entry.keys) ~= "string"
      or type(entry.desc) ~= "string"
      or type(entry.context) ~= "string"
    then
      return {}
    end
  end
  indexed = entries
  return entries
end

local function leader_alias(lhs, prefix, name)
  if prefix ~= "" and vim.startswith(lhs, prefix) then return name .. lhs:sub(#prefix + 1) end
end

local function description(map)
  -- Telescope prefixes native help labels in the actual map metadata.
  return (map.desc or map.rhs or "Lua callback"):gsub("^telescope|", "")
end

-- A script location describes where the mapping was set. For Lua mappings
-- without a line number, show the callback definition when available.
local function origin(map, scripts)
  local path, line = scripts[map.sid], map.lnum
  if not path or not line or line <= 0 then
    if type(map.callback) ~= "function" then return "" end
    local info = debug.getinfo(map.callback, "S")
    if info.source:sub(1, 1) ~= "@" then return "" end
    path, line = info.source:sub(2), info.linedefined
  end
  path = path:gsub("\\", "/")
  path = path:match("([^/]+/lua/.+)$") or path:match("([^/]+/[^/]+)$") or path
  return "  · " .. path .. ":" .. line
end

local function entries_for_buffer(searchable)
  local entries, live, scripts = {}, {}, {}
  for _, script in ipairs(vim.fn.getscriptinfo()) do
    scripts[script.sid] = script.name
  end
  local source = vim.api.nvim_get_current_buf()
  local leader = vim.fn.keytrans(vim.g.mapleader or "\\")
  local localleader = vim.fn.keytrans(vim.g.maplocalleader or "\\")
  local function add(map, mode, label, here)
    local lhs = vim.fn.keytrans(map.lhsraw)
    local alias = leader_alias(lhs, leader, "<leader>")
    local local_alias = leader_alias(lhs, localleader, "<localleader>")
    local keys = alias or local_alias or lhs
    local desc = description(map)
    local display = ("[%s] [%s]  %s  %s%s"):format(
      label,
      modes(mode),
      keys,
      desc,
      origin(map, scripts)
    )
    local entry = {
      value = map,
      display = display,
      ordinal = searchable
        and table.concat({ display, lhs, local_alias or "", map.rhs or "" }, " "),
      replay = here and mode == "n",
    }
    entries[#entries + 1] = entry
    if here then live[keys .. "\0" .. desc:lower()] = entry end
    return entry
  end

  -- maplist() includes both layers. A local x-map can shadow only the
  -- Visual half of a global v-map. Ask Neovim about candidate collisions,
  -- including alternate key encodings such as <C-I> and <Tab>.
  local maps, locals = owner.actions(vim.fn.maplist()), {}
  for _, map in ipairs(maps) do
    if map.buffer == 1 then
      locals[map.lhsraw] = true
      if map.lhsrawalt then locals[map.lhsrawalt] = true end
    end
  end
  for _, map in ipairs(maps) do
    local expanded = map.mode:gsub(" ", "nxso"):gsub("v", "xs"):gsub("!", "ic")
    for mode in expanded:gmatch(".") do
      local label = map.buffer == 1 and "Active buffer #" .. source or "Active global"
      local winner
      if map.buffer == 0 and (locals[map.lhsraw] or locals[map.lhsrawalt]) then
        local effective = vim.fn.maparg(map.lhs, mode, false, true)
        if effective.buffer == 1 then
          winner = effective
          label = "Shadowed global"
        end
      end
      local entry = add(map, mode, label, not winner)
      if winner then
        local note = "  → buffer #"
          .. source
          .. " wins: "
          .. description(winner)
          .. origin(winner, scripts)
        entry.display = entry.display .. note
        if searchable then entry.ordinal = entry.ordinal .. note end
      end
    end
  end

  -- Query locals without entering other windows. The empty and ! mode
  -- groups cover n/x/s/o and i/c respectively, including multi-mode maps.
  -- Group repetitions for this invocation only, before formatting them.
  local seen = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if buf ~= source and vim.api.nvim_buf_is_loaded(buf) then
      local ft = vim.bo[buf].filetype
      local label = "Other " .. (ft ~= "" and ft .. " " or "") .. "buffer #" .. buf
      for _, group in ipairs({ "", "!", "t", "l" }) do
        for _, map in ipairs(owner.actions(vim.api.nvim_buf_get_keymap(buf, group))) do
          local id = ft
            .. "\0"
            .. map.mode
            .. "\0"
            .. map.lhsraw
            .. "\0"
            .. (map.desc or map.rhs or "")
          local existing = seen[id]
          if existing then
            existing.extra = (existing.extra or 0) + 1
          else
            seen[id] = add(map, map.mode, label, false)
          end
        end
      end
    end
  end
  for _, entry in pairs(seen) do
    if entry.extra then entry.display = entry.display .. "  (+" .. entry.extra .. " more)" end
  end
  for _, ref in ipairs(guide_entries()) do
    local info = ref.desc .. "  [" .. ref.context .. "]"
    -- Only fold identical actions into the live result. A local override
    -- can use the very same chord for an entirely different operation.
    local same = live[ref.keys .. "\0" .. ref.desc:lower()]
    if same then
      if searchable then same.ordinal = same.ordinal .. " " .. ref.context end
    else
      local keys = searchable
        and ref.keys:gsub("<(%w+)>", { leader = leader, localleader = localleader })
      entries[#entries + 1] = {
        display = "[Guide]  " .. ref.keys .. "  " .. info,
        ordinal = searchable and table.concat({ ref.keys, info, keys }, " "),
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
  for _, entry in ipairs(entries_for_buffer(false)) do
    lines[#lines + 1] = entry.display:gsub("[\r\n]+", " ")
  end
  table.sort(lines)
  return lines
end

function M.open()
  local actions = require("telescope.actions")
  local state = require("telescope.actions.state")
  local win, buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
  local opts = { wrap_results = true }
  require("telescope.pickers")
    .new(opts, {
      prompt_title = "Keymaps",
      results_title = "Shortcuts by mode and context",
      finder = require("telescope.finders").new_table({
        results = entries_for_buffer(true),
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
            entry.replay
            and vim.api.nvim_win_is_valid(win)
            and vim.api.nvim_get_current_win() == win
            and vim.api.nvim_get_current_buf() == buf
          then
            local current = vim.fn.maparg(map.lhs, "n", false, true)
            if current.mode == map.mode and owner.same(current, map) then
              vim.api.nvim_feedkeys(map.lhsraw, "mt", false)
              return
            end
          end
          if entry.replay then
            vim.notify(
              "Mapping or source changed. Reopen the picker to check the binding.",
              vim.log.levels.WARN
            )
          else
            vim.notify(entry.display)
          end
        end)
        return true
      end,
    })
    :find()
end

return M
