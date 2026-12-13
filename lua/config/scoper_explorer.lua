-- Optional host adapter: neither plugin depends on the other. Decorate existing
-- name components; optionally filter scanned items before Neo-tree builds nodes.
local M = {}
local enabled, override
local filter_enabled, filter_override
local setup_id = 0
local cached, owner, timer, generation = nil, nil, nil, 0

-- A failed snapshot must not be retried for every row in a render.
-- Explicit toggles provide a retry boundary even without ScoperChanged.
local function invalidate()
  cached, owner = nil, nil
end
local configured, detach_filter

local function refresh()
  local manager = package.loaded["neo-tree.sources.manager"]
  if type(manager) == "table" and type(manager.refresh) == "function" then
    pcall(manager.refresh, "filesystem")
  end
end

local function redraw()
  local manager = package.loaded["neo-tree.sources.manager"]
  if type(manager) == "table" and type(manager.redraw) == "function" then
    pcall(manager.redraw, "filesystem")
  end
end

function M.toggle()
  if enabled == nil then
    local option = require("config.settings").get("explorer.scope_markers", false)
    enabled = option == true or type(option) == "table" and option.enabled == true
  end
  enabled = not enabled
  override = enabled
  invalidate()
  redraw()
  vim.notify("Explorer scope markers: " .. (enabled and "ON" or "OFF"))
end

function M.configure(opts, options, filter_option)
  filter_enabled = filter_option == true
  if filter_override ~= nil then filter_enabled = filter_override end
  -- Configure runs inside Neo-tree loading; toggles themselves never load it.
  if filter_enabled then pcall(require, "neo-tree.ui.renderer") end
  -- Reload defaults normally; an explicit toggle owns this editor's choice.
  enabled = options == true or type(options) == "table" and options.enabled == true
  if override ~= nil then enabled = override end
  options = type(options) == "table" and vim.deepcopy(options) or {}
  options.enabled = true
  M.setup(opts, options)
end
local wrappers = setmetatable({}, { __mode = "k" })

local function cancel()
  generation = generation + 1
  if timer then
    if not timer:is_closing() then
      timer:stop()
      timer:close()
    end
    timer = nil
  end
end

-- Filtering and decorating can visit the same file in a single redraw.
-- The matcher belongs to one ScoperChanged generation. Preserve both true
-- and false results, but let failed/unknown decisions be retried.
local FILE_LIMIT = 8192

local function file_decisions(matcher)
  -- A FIFO ring keeps lookup cheap and lets a newly visited subtree displace
  -- old entries without retaining every path seen since the last scope edit.
  local files, order, slot = {}, {}, 1
  return function(path, keep_existing)
    local known = files[path]
    if known ~= nil then return known end
    local result = matcher(path)
    if type(result) == "boolean" and (not keep_existing or not order[slot]) then
      local oldest = order[slot]
      -- Insert first. At exactly 8192 live keys, deleting first can make
      -- LuaJIT rebuild a full hash table on every replacement.
      order[slot], files[path] = path, result
      if oldest then files[oldest] = nil end
      slot = slot % FILE_LIMIT + 1
    end
    return result
  end
end

-- Promoting :tcd to :cd can skip DirChanged. Give Scoper a chance to
-- emit ScoperChanged before reusing the matcher. Only a global cwd change
-- warrants copying a public snapshot, never a file row or ordinary redraw.
local observed_cwd
local function observe_project()
  local cwd = vim.fn.getcwd(-1, -1)
  if observed_cwd == cwd then return end
  observed_cwd = cwd
  local scoper = package.loaded.scoper
  if type(scoper) == "table" and type(scoper.snapshot) == "function" then
    local ok = pcall(scoper.snapshot)
    if not ok then invalidate() end
  end
end

local function capture()
  local scoper = package.loaded.scoper
  if cached and owner == scoper then return cached end
  -- A provider can emit ScoperChanged synchronously, even during matcher
  -- construction. The placeholder prevents recursive probes and identifies
  -- this attempt. Never publish helpers from an invalidated capture.
  local pending = {}
  owner, cached = scoper, pending
  local function current()
    return cached == pending and package.loaded.scoper == scoper
  end
  if
    type(scoper) ~= "table"
    or type(scoper.snapshot) ~= "function"
    or type(scoper.matcher) ~= "function"
  then
    return pending
  end
  local ok, snapshot = pcall(scoper.snapshot)
  if
    not ok
    or not current()
    or type(snapshot) ~= "table"
    or not snapshot.enabled
    or type(snapshot.root) ~= "string"
  then
    return pending
  end
  local matched, matcher = pcall(scoper.matcher, snapshot.root)
  if not matched or not current() or type(matcher) ~= "function" then return pending end
  local result = { root = snapshot.root, scope = snapshot.scope, matches = file_decisions(matcher) }
  if type(scoper.excluded_directory_matcher) == "function" then
    local ok_dir, excluded = pcall(scoper.excluded_directory_matcher, snapshot.root)
    if not current() then return pending end
    if ok_dir and type(excluded) == "function" then result.excluded_directory = excluded end
  end
  cached = result
  return result
end

local function path_key(path)
  local windows = vim.fn.has("win32") == 1
  local key = vim.fs.normalize(path, { expand_env = false, win = windows }):gsub("/+$", "")
  return windows and key:lower() or key
end

-- All rows in a render share a tree path. Cache only the last comparison so
-- rerooting a tree takes effect immediately and the cache stays bounded.
local function related_tree_key(scope, tree)
  if type(tree) ~= "string" then return nil end
  if scope.tree ~= tree then
    scope.root_key = scope.root_key or path_key(scope.root)
    local path, base = path_key(tree), scope.root_key
    local related = path == base or path:sub(1, #base + 1) == base .. "/"
    scope.tree, scope.tree_key = tree, related and path or nil
    scope.prefix = tree .. "/"
  end
  return scope.tree_key
end

-- Most directory rows use the exact tree prefix. A real child component
-- with no parent steps cannot be the root. Fall back to the full comparison
-- for alternate separators, case, dot segments or a different spelling.
local function tree_root(scope, path, tree_path)
  if path == scope.tree then return true end
  local offset = #scope.prefix + 1
  if
    path:find(scope.prefix, 1, true) == 1
    and not path:find("..", offset, true)
    and path:find("[^./\\]", offset)
  then
    return false
  end
  return path_key(path) == tree_path
end

-- Only prune proven exclusions. Keep the tree root and uncertain directories so
-- navigation works without recursively discovering descendants on disk.
local function filter_items(items, scope, tree_path, scan)
  local result = {}
  for _, item in ipairs(items) do
    local path = item.path or item.id
    local keep = true
    if type(path) == "string" then
      if item.type == "file" then
        -- Limit admissions across the whole traversal, including children.
        -- Otherwise the tail of a large scan evicts its own head, and the
        -- next identical scan can miss on every file.
        scan.files = scan.files + 1
        keep = scope.matches(path, scan.files > FILE_LIMIT) ~= false
      elseif item.type == "directory" and scope.excluded_directory then
        keep = tree_root(scope, path, tree_path) or not scope.excluded_directory(path)
      end
    end
    if keep then
      -- The renderer can mutate rows. Keep a private shallow copy and
      -- rebuild children separately, without a generic merge for every node.
      local copy = {}
      for key, value in pairs(item) do
        copy[key] = value
      end
      if item.children then copy.children = filter_items(item.children, scope, tree_path, scan) end
      result[#result + 1] = copy
    elseif item.type == "file" and item.children then
      -- An excluded nesting parent must not hide included nested files.
      for _, child in ipairs(filter_items(item.children, scope, tree_path, scan)) do
        child.is_nested = false
        result[#result + 1] = child
      end
    end
  end
  return result
end

local function set_filter(attach)
  if detach_filter then
    detach_filter()
    detach_filter = nil
  end
  if not attach then return end
  local renderer = package.loaded["neo-tree.ui.renderer"]
  if type(renderer) ~= "table" or type(renderer.show_nodes) ~= "function" then return end
  -- Neo-tree has no configurable membership predicate. Only the opt-in
  -- filesystem filter needs this hook. Markers use the name component.
  local original, active = renderer.show_nodes, true
  local function show_nodes(items, state, parent, callback)
    if active and items and state.name == "filesystem" then
      observe_project()
      local scope = capture()
      local tree_key = scope.root and related_tree_key(scope, state.path)
      if tree_key then
        local ok, filtered = pcall(filter_items, items, scope, tree_key, { files = 0 })
        -- A predicate can synchronously invalidate the scope mid-scan.
        if ok and cached == scope and owner == package.loaded.scoper then items = filtered end
      end
    end
    return original(items, state, parent, callback)
  end
  renderer.show_nodes = show_nodes
  detach_filter = function()
    -- A later customization can capture this function. Retire that copy
    -- even when the renderer itself now belongs to the other customization.
    active = false
    if renderer.show_nodes == show_nodes then renderer.show_nodes = original end
  end
end

function M.toggle_filter()
  if filter_enabled == nil then
    filter_enabled = require("config.settings").get("explorer.scope_filter", false) == true
  end
  filter_enabled = not filter_enabled
  filter_override = filter_enabled
  invalidate()
  if configured then
    -- The full refresh also handles any queued scope change.
    cancel()
    set_filter(filter_enabled)
    refresh()
  end
  vim.notify("Explorer scope filter: " .. (filter_enabled and "ON" or "OFF"))
end

function M.decorate(original, options)
  local id = setup_id
  return function(config, node, state)
    local result = original(config, node, state)
    if type(result) ~= "table" or type(result.text) ~= "string" then return result end
    if id ~= setup_id or enabled == false then return result end
    local root = node.type == "directory" and node:get_depth() == 1
    if root then observe_project() end
    local scope = capture()
    if not scope.root or not related_tree_key(scope, state.path) then return result end
    if root and options.show_scope ~= false then
      result = vim.tbl_extend("force", {}, result)
      result.text = result.text .. " [scope: " .. tostring(scope.scope or "active") .. "]"
    end
    if node.type == "file" or node.type == "directory" and scope.excluded_directory then
      local path = node:get_id()
      if type(path) ~= "string" then return result end
      local directory = node.type == "directory"
      local ok, value
      if directory then
        ok, value = pcall(scope.excluded_directory, path)
      else
        -- When filtering owns admission, drawing an overflow row must not
        -- evict the first row just before the next scan.
        ok, value = pcall(scope.matches, path, filter_enabled)
      end
      if cached ~= scope or owner ~= package.loaded.scoper then return result end
      if ok and (directory and value == true or not directory and value == false) then
        result = vim.tbl_extend("force", {}, result)
        local marker = options.marker or "-"
        result.text = (marker ~= "" and marker .. " " or "") .. result.text
        if options.dim ~= false then result.highlight = options.highlight or "NeoTreeDimText" end
      end
    end
    return result
  end
end

function M.setup(opts, options)
  -- Other customizations can retain our hooks even after replacing them.
  setup_id = setup_id + 1
  cancel()
  configured = options == true or type(options) == "table" and options.enabled == true
  set_filter(configured and filter_enabled)
  invalidate()
  local group = vim.api.nvim_create_augroup("config_scoper_explorer", { clear = true })
  local existing = opts.filesystem and opts.filesystem.components
  if existing then
    while wrappers[existing.name] do
      existing.name = wrappers[existing.name]
    end
  end
  if not configured then return end
  observed_cwd = vim.fn.getcwd(-1, -1)
  options = type(options) == "table" and options or {}
  opts.filesystem = opts.filesystem or {}
  opts.filesystem.components = opts.filesystem.components or {}
  local components = opts.filesystem.components
  local original = components.name or require("neo-tree.sources.common.components").name
  components.name = M.decorate(original, options)
  wrappers[components.name] = original
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "ScoperChanged",
    callback = function()
      invalidate()
      cancel()
      if enabled == false and not filter_enabled then return end
      local ticket = generation
      timer = vim.defer_fn(function()
        if ticket ~= generation then return end
        timer = nil
        if filter_enabled then
          refresh() -- Rebuild pruned trees; also restores entries when Scoper is OFF.
          return
        end
        if enabled == false then return end
        redraw() -- Only visible trees, without rescanning.
      end, options.debounce_ms or 100)
    end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", { group = group, callback = cancel })
end

return M
