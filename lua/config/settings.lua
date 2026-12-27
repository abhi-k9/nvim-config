-- Read machine settings at startup. Trusted Lua can register per-project
-- settings with for_project(). This module never loads files from a project.
-- See docs/configuration/customization.md for supported keys and examples.
local M = {}
local values, projects, captured = {}, {}, {}
local matched
local source, loaded = nil, false
local load_state, default_root

local function copy(value)
  return type(value) == "table" and vim.deepcopy(value) or value
end

local function at(tbl, path)
  for part in path:gmatch("[^.]+") do
    if type(tbl) ~= "table" then return nil end
    tbl = tbl[part]
  end
  return tbl
end

-- Merge nested dictionaries. A list or empty table replaces the whole
-- value, so a user can clear a default list without retaining old entries.
local function merge(base, override)
  if type(base) ~= "table" or type(override) ~= "table" then return copy(override) end
  if next(override) == nil or vim.islist(base) or vim.islist(override) then
    return copy(override)
  end
  local result = copy(base)
  for key, value in pairs(override) do
    result[key] = result[key] ~= nil and merge(result[key], value) or copy(value)
  end
  return result
end

local function global_cwd()
  return vim.fn.getcwd(-1, -1)
end

local function absolute(path, base)
  return require("config.util").absolute_path(path, base, true)
end

local function key(path, cwd)
  path = absolute(path, cwd)
  return vim.fn.has("win32") == 1 and path:lower() or path
end

local function matching_projects()
  -- Match the global working directory, even when :lcd or :tcd changes
  -- the active window. Apply parent settings first so the closest root wins.
  if next(projects) == nil then return end
  local raw = global_cwd()
  if matched and matched.cwd == raw then return matched end
  local cwd, out = key(raw, raw), {}
  for root, item in pairs(projects) do
    local prefix = root:sub(-1) == "/" and root or root .. "/"
    if cwd == root or cwd:sub(1, #prefix) == prefix then out[#out + 1] = item end
  end
  table.sort(out, function(a, b)
    return #a.root < #b.root
  end)
  matched = { cwd = raw, path = cwd, projects = out, sections = {} }
  return matched
end

-- Merge only the requested section, once per global directory. Keep
-- returning copies to callers and never cache the result of a resolver.
local function section_value(section)
  local matches = matching_projects()
  if not matches or #matches.projects == 0 then return values[section] end
  if matches.sections[section] ~= nil then return matches.sections[section] end
  local effective = values[section]
  -- Lua settings can compute section values through __index.
  local cacheable = getmetatable(values) == nil
  for _, project in ipairs(matches.projects) do
    if getmetatable(project.values) then cacheable = false end
    local override = project.values[section]
    if override ~= nil then effective = merge(effective, override) end
  end
  if cacheable then matches.sections[section] = effective end
  return effective
end

-- Read a dotted key such as "search.root". Only a missing value uses the
-- fallback. Return a copy so one caller cannot change another caller's settings.
function M.get(path, fallback)
  local section, tail = path:match("^([^.]+)%.?(.*)$")
  local effective = section_value(section)
  local value
  if tail == "" then
    value = effective
  else
    value = at(effective, tail)
  end
  if value == nil then value = fallback end
  return copy(value)
end

-- Check types after merging project settings. A malformed value can need
-- a safer fallback than an omitted key, especially for automatic actions.
function M.boolean(path, default, invalid)
  local value = M.get(path, default)
  if type(value) == "boolean" then return value end
  if invalid == nil then invalid = default end
  vim.notify_once(
    path .. " must be a boolean. Using " .. tostring(invalid) .. ".",
    vim.log.levels.WARN
  )
  return invalid
end

function M.string_list(path, default, nonempty)
  local value = M.get(path, default)
  if value == nil then return nil end
  if type(value) == "table" and vim.islist(value) then
    local valid = true
    for _, item in ipairs(value) do
      if type(item) ~= "string" or (nonempty and item == "") then
        valid = false
        break
      end
    end
    if valid then return value end
  end
  local kind = nonempty and "non-empty strings" or "strings"
  vim.notify_once(
    path .. " must be a list of " .. kind .. ". Using the default.",
    vim.log.levels.WARN
  )
  return copy(default)
end

-- An invalid retention or autosave threshold must not start destructive work.
function M.limit(path, default, minimum)
  local value = M.get(path, default)
  if value == false then return false end
  if
    type(value) == "number"
    and value > 0
    and value < math.huge
    and (not minimum or value >= minimum)
  then
    return value
  end
  local range = minimum and ("a number >= " .. minimum) or "a positive number"
  vim.notify_once(
    path .. " must be " .. range .. " or false. Disabling this limit.",
    vim.log.levels.WARN
  )
  return false
end

function M.configure(opts)
  assert(type(opts) == "table", "configuration must be a table")
  matched = nil
  for name, value in pairs(opts) do
    values[name] = values[name] ~= nil and merge(values[name], value) or copy(value)
  end
end

function M.for_project(root, opts)
  assert(type(root) == "string" and root ~= "", "project root must be a nonempty path")
  assert(type(opts) == "table", "project configuration must be a table")
  local identity = key(root, global_cwd())
  matched = nil
  projects[identity] = { root = identity, values = copy(opts) }
end

function M.reset()
  matched = nil
  values, projects, captured = {}, {}, {}
  source, loaded = nil, false
  load_state, default_root = nil, nil
end

local function load(path, fallback_root)
  matched = nil
  values, projects = {}, {}
  source, loaded = path, true
  load_state, default_root = "failed", fallback_root
  if path == false or path == nil then
    load_state = "disabled"
    return true
  end
  assert(type(path) == "string", "local configuration path must be a string or false")
  local stat, stat_err, stat_code = vim.uv.fs_lstat(path)
  if not stat and stat_code == "ENOENT" then
    if fallback_root then return M.load(vim.fs.joinpath(fallback_root, "local.json")) end
    load_state = "missing"
    return true
  end
  if stat and stat.type == "link" then
    stat, stat_err = vim.uv.fs_stat(path)
  end
  if not stat or stat.type ~= "file" then
    stat_err = stat_err or "expected a regular file"
    vim.notify(
      "Local configuration could not be read: " .. path .. " (" .. tostring(stat_err) .. ")",
      vim.log.levels.ERROR
    )
    return false, stat_err
  end
  local ok, result = pcall(function()
    if path:lower():match("%.json$") then
      -- Text-mode readfile turns embedded NUL bytes into legal JSON whitespace.
      -- Preserve support for a leading UTF-8 BOM when reading the original bytes.
      local text = vim.fn.readfile(path, "B"):gsub("^\239\187\191", "")
      assert(not text:find("\0", 1, true), "unexpected NUL byte in JSON")
      -- Empty JSON arrays and objects can both decode to empty Lua tables.
      assert(text:match("^%s*{"), "expected a JSON object")
      local decoded = vim.json.decode(text)
      return decoded
    end
    return dofile(path)
  end)
  -- local.lua can register and read project overrides before returning.
  matched = nil
  if ok and type(result) == "table" then
    values = copy(result)
    load_state = "loaded"
    return true
  end
  values, projects = {}, {}
  local message = ok and "expected a returned table" or tostring(result)
  vim.notify(
    "Local configuration could not be loaded: " .. path .. " (" .. message .. ")",
    vim.log.levels.ERROR
  )
  return false, message
end

function M.load(path)
  return load(path)
end

-- was_set is shared by both scopes. The last setter belongs to each scope,
-- so a :setlocal alone must not capture Neovim's untouched global default.
local function capture(name, scope, target, global_only)
  if not global_only then
    local info = vim.api.nvim_get_option_info2(name, { scope = scope })
    if info.last_set_sid == 0 and info.last_set_chan == 0 then return end
  end
  local ok, value = pcall(vim.api.nvim_get_option_value, name, { scope = scope })
  if ok then captured[#captured + 1] = { name = name, target = target, value = value } end
end

function M.capture_options()
  captured = {}
  local buf, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
  for name, info in pairs(vim.api.nvim_get_all_options_info()) do
    if info.was_set then
      capture(name, "global", { scope = "global" }, info.scope == "global")
      if info.scope == "buf" then
        capture(name, "local", { buf = buf })
      elseif info.scope == "win" then
        capture(name, "local", { win = win, scope = "local" })
      end
    end
  end
end

function M.apply_globals()
  local globals = M.get("globals", {})
  if type(globals) ~= "table" then
    vim.notify("Local globals must be a table", vim.log.levels.ERROR)
    return false
  end
  for name, value in pairs(globals) do
    local ok, err = pcall(function()
      vim.g[name] = copy(value)
    end)
    if not ok then
      vim.notify(
        "Invalid local global " .. tostring(name) .. ": " .. tostring(err),
        vim.log.levels.ERROR
      )
    end
  end
  return true
end

-- init.lua calls this after loading config.options. Restore choices made
-- before startup first, then let the local options table take precedence.
function M.apply_options()
  for _, item in ipairs(captured) do
    local ok, err = pcall(vim.api.nvim_set_option_value, item.name, item.value, item.target)
    if not ok then
      vim.notify(
        "Invalid pre-set option " .. item.name .. ": " .. tostring(err),
        vim.log.levels.ERROR
      )
    end
  end
  local options = M.get("options", {})
  if type(options) ~= "table" then
    vim.notify("Local options must be a table", vim.log.levels.ERROR)
    return false
  end
  for name, value in pairs(options) do
    local ok, err = pcall(function()
      vim.opt[name] = value
    end)
    if not ok then
      vim.notify(
        "Invalid local option " .. tostring(name) .. ": " .. tostring(err),
        vim.log.levels.ERROR
      )
    end
  end
  return true
end

-- With no explicit path, try local.lua first. Only a missing file permits
-- the local.json fallback. An error in local.lua must stay visible.
function M.bootstrap(config_root)
  if loaded then return end
  M.capture_options()
  local path = vim.g.config_local_file
  if path == nil then
    load(vim.fs.joinpath(config_root, "local.lua"), config_root)
  elseif path == false or type(path) == "string" then
    M.load(path)
  else
    vim.notify("g:config_local_file must be a filename or false", vim.log.levels.ERROR)
    M.load(false)
  end
  M.apply_globals()
end

local function evaluate(value, base, fallback)
  -- Only a user resolver consumes the buffer context. Literal roots use global cwd.
  if type(value) == "function" then
    local ctx = {
      cwd = base,
      filename = vim.api.nvim_buf_get_name(0),
      bufnr = vim.api.nvim_get_current_buf(),
    }
    value = value(ctx)
    base = ctx.cwd
  end
  if value == nil or value == false then return fallback end
  assert(type(value) == "string" and value ~= "", "root resolver must return a path or nil")
  return absolute(value, base)
end

-- Scoper passes a directory string to its callback and accepts an empty
-- path as its default. Resolve before Scoper normalizes the path lexically.
function M.scoper_root(selected, cwd)
  if type(selected) == "function" then selected = selected(cwd) end
  if selected == "" then return cwd end
  return evaluate(selected, cwd, cwd)
end

-- Reports need to recognize a callback without running it. Only a missing
-- project.root inherits Scoper's value and its different callback signature.
function M.project_root_setting()
  local selected = M.get("project.root")
  if selected ~= nil then return selected, "project" end
  return M.get("scoper.project.root"), "scoper"
end

function M.project_root()
  local cwd = global_cwd()
  local selected, source_name = M.project_root_setting()
  if source_name == "scoper" then return M.scoper_root(selected, cwd) end
  return evaluate(selected, cwd, cwd)
end

-- Resolve directories at the point of use. "project" follows the global
-- directory and its overrides. "scope" can use an already loaded Scoper.
-- "file" falls back to the current window directory for unnamed buffers.
function M.resolve(intent)
  if intent == "project" then return M.project_root() end
  if intent == "scope" then
    local scoper = package.loaded.scoper
    if type(scoper) == "table" and type(scoper.snapshot) == "function" then
      return scoper.snapshot().root or M.project_root()
    end
    return M.project_root()
  end
  if intent == "file" then
    local name = vim.api.nvim_buf_get_name(0)
    if name ~= "" and not name:match("^%a[%w+.-]*://") then return vim.fs.dirname(name) end
  end
  -- An explicit window scope also works inside nvim_win_call, which changes
  -- the current window without changing the process working directory.
  local cwd = vim.fn.getcwd(0, 0)
  if intent == nil or intent == "cwd" or intent == "file" then return cwd end
  return evaluate(intent, global_cwd(), cwd)
end

function M.plugin_specs()
  local specs = M.get("plugins", {})
  if type(specs) ~= "table" or not vim.islist(specs) then
    vim.notify("Local plugins must be a list of Lazy specs", vim.log.levels.ERROR)
    return {}
  end
  return specs
end

-- Inspect only what was loaded. Re-reading trusted Lua would repeat side effects.
-- Drop user metatables before traversal or merging (including __index callbacks).
function M.inspection()
  local function plain(value, seen)
    if type(value) ~= "table" then return value end
    if seen[value] then return seen[value] end
    local out = vim.islist(value) and {} or vim.empty_dict()
    seen[value] = out
    for k, v in next, value do
      out[k] = plain(v, seen)
    end
    return out
  end
  local name = "machine"
  if type(source) == "string" then
    local file = vim.fs.basename(source)
    name = (file == "local.lua" or file == "local.json") and file
      or (source:lower():match("%.json$") and "custom JSON" or "custom Lua")
  end
  local layers = { { name = name, values = plain(values, {}) } }
  local effective = vim.tbl_extend("force", {}, layers[1].values)
  local matches = matching_projects()
  for i, project in ipairs(matches and matches.projects or {}) do
    local overrides = plain(project.values, {})
    -- Reuse the exact match, even for aliases. Identify roots by distance
    -- from the global cwd without disclosing the user's directory names.
    local _, levels = matches.path:sub(#project.root + 1):gsub("[^/]+", "")
    local location = levels == 0 and "." or string.rep("../", levels):sub(1, -2)
    layers[#layers + 1] = { name = "project " .. i .. " (" .. location .. ")", values = overrides }
    for section, value in pairs(overrides) do
      effective[section] = merge(effective[section], value)
    end
  end
  return {
    layers = layers,
    values = effective,
    state = load_state or "not loaded",
    shadowed = default_root ~= nil
      and vim.uv.fs_lstat(vim.fs.joinpath(default_root, "local.json")) ~= nil,
  }
end

function M.info()
  return { source = source, projects = vim.tbl_keys(projects) }
end

return M
