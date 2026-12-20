-- Advisory checks on the loaded layers. Don't call resolvers, conditions,
-- registry bridges or Lazy opts. Only report trusted paths and expected shapes.
local schema = require("config.settings_schema")
local intent = require("config.tool_intent")
local M = {}

local function dictionary(v)
  return type(v) == "table" and (not next(v) or not vim.islist(v))
end

local function text(v)
  return type(v) == "string" and v ~= ""
end

local function resolver(v)
  return text(v) or type(v) == "function"
end

local function limit(v)
  return type(v) == "number" and v > 0 and v < math.huge
end

local function delay(v)
  return type(v) == "number" and v >= 0 and v % 1 == 0
end

local checks = {
  text = { "nonempty string", text },
  resolver = { "nonempty string or callback", resolver },
  root = {
    "path, root policy, callback or false",
    function(v)
      return resolver(v) or v == false
    end,
  },
  scope_root = {
    "path or callback",
    function(v)
      return v == "" or resolver(v)
    end,
  },
  optional_resolver = {
    "nonempty string, callback or false",
    function(v)
      return resolver(v) or v == false
    end,
  },
  optional_path = {
    "path or false",
    function(v)
      return text(v) or v == false
    end,
  },
  dictionary = { "dictionary", dictionary },
  predicate = {
    "boolean or callback",
    function(v)
      return type(v) == "boolean" or type(v) == "function"
    end,
  },
  toggle = {
    "boolean or dictionary",
    function(v)
      return type(v) == "boolean" or dictionary(v)
    end,
  },
  limit = {
    "positive finite number or false",
    function(v)
      return v == false or limit(v)
    end,
  },
  threshold = {
    "finite number >= 1 or false",
    function(v)
      return v == false or limit(v) and v >= 1
    end,
  },
  delay = { "nonnegative integer", delay },
  timeout = {
    "integer from 1 to 3600000",
    function(v)
      return delay(v) and v >= 1 and v <= 3600000
    end,
  },
}

local lists = {
  list = { "list" },
  strings = {
    "list of strings",
    function(v)
      return type(v) == "string"
    end,
  },
  names = { "list of nonempty strings", text },
  characters = {
    "list of single characters",
    function(v)
      return text(v) and vim.fn.strchars(v) == 1
    end,
  },
  directories = {
    "list of directory names",
    function(v)
      return text(v) and not v:find("[/\\\r\n]")
    end,
  },
  servers = {
    "list of server names with optional @version",
    function(v)
      return pcall(intent.identity, v)
    end,
  },
  packages = {
    "list of names or package entries with consistent pins",
    function(v)
      if type(v) == "table" then
        if
          v.condition ~= nil
          and type(v.condition) ~= "boolean"
          and type(v.condition) ~= "function"
        then
          return false
        end
        if v.install_condition ~= nil and type(v.install_condition) ~= "function" then
          return false
        end
      end
      return pcall(intent.package, v)
    end,
  },
}

local function expected(kind, value)
  local check = checks[kind]
  if check then
    if not check[2](value) then return check[1] end
  elseif lists[kind] then
    local label, valid = unpack(lists[kind])
    if type(value) ~= "table" or not vim.islist(value) then return label end
    if valid then
      for i, item in ipairs(value) do
        if not valid(item) then return label .. " (check item " .. i .. ")" end
      end
    end
  elseif kind:find("|", 1, true) then
    if not vim.tbl_contains(vim.split(kind, "|", { plain = true }), value) then return kind end
  elseif type(value) ~= kind then
    return kind
  end
end

-- Only compare short setting identifiers against their own siblings.
local function distance(a, b)
  local prev, row = {}, { [0] = 0 }
  for j = 1, #b do
    row[j] = j
  end
  for i = 1, #a do
    prev, row = row, prev
    row[0] = i
    for j = 1, #b do
      local cost = a:byte(i) == b:byte(j) and 0 or 1
      row[j] = math.min(row[j - 1] + 1, prev[j] + 1, prev[j - 1] + cost)
    end
  end
  return row[#b]
end

local function unknown(parent, key, children, warn)
  local prefix = parent == "" and "" or parent .. "."
  local name, hint = "<unknown>", ""
  if type(key) == "string" and #key <= 40 and key:match("^[a-z][a-z_]*$") then
    local best = #key < 5 and 2 or 3
    for _, candidate in ipairs(vim.fn.sort(vim.tbl_keys(children))) do
      -- Each extra character costs at least one edit. A tie cannot
      -- displace the first matching sibling in sorted order.
      if math.abs(#key - #candidate) < best then
        local score = distance(key, candidate)
        if score < best then
          best, name, hint = score, key, ". Did you mean " .. children[candidate] .. "?"
        end
      end
    end
  end
  if name == "<unknown>" then
    hint = ". Check :ConfigInfo " .. (parent == "" and "<Tab>" or parent)
  end
  warn(prefix .. name, "unknown setting" .. hint)
end

local function entries(path, values, warn)
  -- Don't traverse free-form plugin specs, globals or lists of user data.
  if
    path ~= "options"
    and path ~= "lsp.servers"
    and path ~= "tools.formatters"
    and path ~= "debug.adapters"
    and path ~= "debug.configurations"
  then
    return
  end
  for key, value in pairs(values) do
    local t = type(value)
    if path == "options" then
      local ok, info = pcall(vim.api.nvim_get_option_info2, key, {})
      if not ok then
        warn(path, "unknown Neovim option (check :help options)")
      elseif t ~= info.type and not (info.type == "string" and t == "table") then
        warn(path .. "." .. info.name, "expected " .. info.type)
      end
    elseif path == "lsp.servers" and t ~= "table" and value ~= false then
      warn(path, "expected a table or false for each server")
    elseif path == "tools.formatters" and t ~= "table" then
      warn(path, "expected a formatter list per filetype")
    elseif path == "debug.adapters" and t ~= "table" and t ~= "function" and value ~= false then
      warn(path, "expected a table, function or false per adapter")
    elseif
      path == "debug.configurations"
      and value ~= false
      and (t ~= "table" or not vim.islist(value))
    then
      warn(path, "expected a list or false per filetype")
    end
  end
end

local function visit(parent, values, warn)
  local children = schema.children[parent]
  if not children then
    entries(parent, values, warn)
    return
  end
  for key, value in pairs(values) do
    local path = children[key]
    if path then
      local field = schema.fields[path]
      local problem = expected(field and field.kind or "dictionary", value)
      if problem then
        warn(path, "expected " .. problem)
      elseif type(value) == "table" then
        visit(path, value, warn)
      end
    elseif parent == "debug" and key == "controls_lifecycle_fix" then
      warn("debug.controls_lifecycle_fix", "obsolete, remove this setting")
    elseif not schema.open[parent] then
      unknown(parent, key, children, warn)
    end
  end
end

-- Compare only statically enabled entries after project replacement. The
-- installer owns the final check including Lazy options and dynamic aliases.
local function conflicts(values, warn)
  local seen = {}
  local function add(name, version, path)
    if seen[name] and seen[name].version ~= version then
      warn(path, "conflicting version requirements with " .. seen[name].path)
    end
    seen[name] = { version = version, path = path }
  end
  local tools = values.tools
  if type(tools) == "table" then
    local servers = type(values.lsp) == "table" and values.lsp.servers
    if type(tools.servers) == "table" then
      for i, entry in ipairs(tools.servers) do
        local ok, name, pin = pcall(intent.identity, entry)
        if ok and not (type(servers) == "table" and servers[name] == false) then
          add(intent.server_packages[name] or name, pin, "tools.servers[" .. i .. "]")
        end
      end
    end
    if type(tools.packages) == "table" then
      for i, entry in ipairs(tools.packages) do
        local ok, name, pin = pcall(intent.package, entry)
        if ok and (type(entry) ~= "table" or entry.condition == nil or entry.condition == true) then
          add(name, pin, "tools.packages[" .. i .. "]")
        end
      end
    end
  end
  local search = values.search
  if type(search) == "table" and type(search.fzf) == "table" then
    for key in pairs(schema.children["search.fzf"]) do
      if
        search.fzf[key] ~= nil
        and type(search.alternate) == "table"
        and search.alternate[key] ~= nil
      then
        warn("search.fzf." .. key, "shadowed by search.alternate." .. key)
      end
    end
  end
  local lsp = type(values.scoper) == "table" and values.scoper.lsp
  if type(lsp) == "table" and lsp.mode ~= nil and lsp.clangd ~= nil then
    warn("scoper.lsp.clangd", "legacy flag combined with scoper.lsp.mode, prefer mode alone")
  end
end

function M.warnings(snapshot)
  local out = {}
  local function check(source)
    return function(path, message)
      out[#out + 1] = source .. "  " .. path .. " — " .. message
    end
  end
  if snapshot.state == "failed" then out[#out + 1] = "Load failed. Check :messages." end
  if snapshot.shadowed then
    out[#out + 1] = "local.json is shadowed by local.lua. Keep one file and restart."
  end
  for _, layer in ipairs(snapshot.layers) do
    visit("", layer.values, check(layer.name))
  end
  conflicts(snapshot.values, check("merged"))
  table.sort(out)
  return out
end

return M
