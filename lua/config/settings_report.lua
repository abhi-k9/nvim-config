-- Show the loaded settings for the current global cwd, not live state inside
-- plugins. Never resolve a callback or stringify a user-controlled object.
local schema = require("config.settings_schema")
local M = {}

local function matches(path, filter)
  return not filter or filter == "" or path == filter or vim.startswith(path, filter .. ".")
end

function M.complete(prefix)
  local keys = {}
  for path in pairs(schema.fields) do
    keys[path] = true
  end
  for path in pairs(schema.children) do
    keys[path] = true
  end
  local out = {}
  for path in pairs(keys) do
    if path ~= "" and vim.startswith(path, prefix) then out[#out + 1] = path end
  end
  table.sort(out)
  return out
end

local function read(values, path)
  local root = values
  for key in path:gmatch("[^.]+") do
    if values == nil then return nil end
    -- A scalar, list or empty dictionary replaces the enclosing section.
    if values ~= root and (type(values) ~= "table" or not next(values) or vim.islist(values)) then
      return nil, true
    end
    values = values[key]
  end
  return values
end

local function display(kind, value)
  if value == vim.NIL then return "null" end
  local t = type(value)
  if t == "function" then return "<callback, not run>" end
  if t == "boolean" or t == "number" then return tostring(value) end
  if t == "table" then
    local list = vim.islist(value)
    if not next(value) then return list and "[]" or "{}" end
    local n = list and #value or vim.tbl_count(value)
    local units = (list and "item" or "key") .. (n == 1 and "" or "s")
    return (list and "[" or "{") .. n .. " " .. units .. (list and "]" or "}")
  end
  -- Only fixed policy words are public. Even a path or command can include
  -- credentials. Don't print arbitrary strings, list items or dictionary keys.
  if t == "string" then
    if
      kind:find("|", 1, true) and vim.tbl_contains(vim.split(kind, "|", { plain = true }), value)
    then
      return value
    end
    if kind == "root" and vim.tbl_contains({ "cwd", "file", "scope", "project" }, value) then
      return value
    end
    return value == "" and '""' or "<custom string>"
  end
  return "<" .. t .. ">"
end

local function describe(snapshot, path)
  local field = schema.fields[path]
  local selected, value = path, read(snapshot.values, path)
  local parent = path:match("^(.*)%.enabled$")
  if parent and type(read(snapshot.values, parent)) == "boolean" then
    selected, value = parent, read(snapshot.values, parent)
  end
  while value == nil and schema.fields[selected].fallback do
    selected = schema.fields[selected].fallback
    value = read(snapshot.values, selected)
  end
  local source, summary = "default", tostring(field.default)
  if value ~= nil then
    summary = display(field.kind, value)
    -- Equality can't establish ownership. A child may explicitly set the
    -- same value as a parent. A dictionary can retain multiple contributors.
    local owners, merging = {}, false
    for _, layer in ipairs(snapshot.layers) do
      local v, cleared = read(layer.values, selected)
      if cleared then merging = false end
      if v ~= nil then
        local dictionary = type(v) == "table" and not vim.islist(v) and next(v) ~= nil
        if not (dictionary and merging) then owners = {} end
        owners[#owners + 1] = layer.name
        merging = dictionary
      end
    end
    source = table.concat(owners, " + ")
    if selected ~= path then source = source .. " via " .. selected end
    if value == false then
      summary = field.kind == "root" and "false (use cwd)" or "false (disabled)"
    end
    source = source .. ", default " .. tostring(field.default)
  end
  return path .. " = " .. summary .. "  [" .. source .. " | " .. field.timing .. "]"
end

function M.lines(filter, validate_only)
  local snapshot = require("config.settings").inspection()
  local lines =
    { "Machine settings — " .. snapshot.layers[1].name .. " (" .. snapshot.state .. ")" }
  local projects = {}
  for i = 2, #snapshot.layers do
    projects[#projects + 1] = snapshot.layers[i].name
  end
  lines[#lines + 1] = "Projects from global cwd, last wins — "
    .. (#projects == 0 and "none" or table.concat(projects, " → "))
  local warnings = require("config.settings_validate").warnings(snapshot)
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Validation warnings (all active layers) — " .. #warnings
  for _, warning in ipairs(warnings) do
    lines[#lines + 1] = "  " .. warning
  end
  if not validate_only then
    lines[#lines + 1] = ""
    lines[#lines + 1] =
      "Selection for this cwd • restart for startup/setup changes. Invalid values may fall back."
    lines[#lines + 1] = "Custom strings and collection contents are hidden."
    local section
    for _, path in ipairs(M.complete("")) do
      if schema.fields[path] and matches(path, filter) then
        local name = path:match("^[^.]+")
        if section ~= name then lines[#lines + 1] = "" end
        section = name
        lines[#lines + 1] = describe(snapshot, path)
      end
    end
    if not section then
      lines[#lines + 1] = "Unknown setting. Use :ConfigInfo <Tab> to list keys."
    end
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Loaded snapshot only. See :ConfigHelp customization."
  return lines
end

function M.show(filter, validate_only)
  return require("config.readonly").open(M.lines(filter, validate_only), {
    title = validate_only and "ConfigValidate" or "ConfigInfo",
  })
end

return M
