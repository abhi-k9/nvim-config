-- Connect Neo-tree's filesystem view to Scoper. Markers decorate the
-- name component. Filtering hides excluded entries before Neo-tree builds
-- the tree. Users can enable either feature independently.
local M = {}
local enabled, override
local filter_enabled, filter_override
local setup_id = 0
local cached, owner, timer, generation = nil, nil, nil, 0

-- Remember a failed snapshot for the entire redraw. Retry after a scope
-- change or an explicit toggle to avoid repeating the failure on every row.
local function invalidate()
  cached, owner = nil, nil
end
local configured, detach_filter

-- A toggle can precede Neo-tree's first load. Only rescans need refresh,
-- a marker change can redraw the visible rows from the current snapshot.
local function update_tree(action)
  local manager = package.loaded["neo-tree.sources.manager"]
  if type(manager) == "table" and type(manager[action]) == "function" then
    pcall(manager[action], "filesystem")
  end
end

local function markers_enabled(options)
  return options == true or type(options) == "table" and options.enabled == true
end

function M.toggle()
  if enabled == nil then
    local option = require("config.settings").get("explorer.scope_markers", false)
    enabled = markers_enabled(option)
  end
  enabled = not enabled
  override = enabled
  invalidate()
  update_tree("redraw")
  vim.notify("Explorer scope markers: " .. (enabled and "ON" or "OFF"))
end

function M.configure(opts, options, filter_option)
  filter_enabled = filter_option == true
  if filter_override ~= nil then filter_enabled = filter_override end
  -- Only load the renderer during Neo-tree setup. Users may toggle the
  -- filter before the explorer has loaded.
  if filter_enabled then pcall(require, "neo-tree.ui.renderer") end
  -- Keep explicit choices for this editor across config reloads.
  enabled = markers_enabled(options)
  if override ~= nil then enabled = override end
  -- Install the component even when hidden so a later toggle needs only a redraw.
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

-- The filter and the name component can both ask about the same path.
-- Reuse a match or exclusion until ScoperChanged. Leave unknown results
-- uncached so the next lookup can try again.
local FILE_LIMIT = 8192

local function file_decisions(matcher)
  -- Evict the oldest path when the cache fills. The ring keeps memory
  -- bounded as the user browses new subtrees.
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

-- Changing the global directory to match a tab's directory can skip
-- DirChanged. Ask Scoper to check for a project switch when the global
-- path changes, before reusing cached decisions.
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
  if vim.fn.has("win32") == 1 then
    return (vim.fs.normalize(path, { plain = true, win = true }):lower():gsub("/+$", ""))
  end
  -- Collapsing alias/.. lexically could apply this project's filter to
  -- another tree. Only paths with parent steps need filesystem resolution.
  local key = require("config.util").literal_path(path, true)
  return key and key:gsub("/+$", "")
end

-- All rows in a render share a tree path. Cache only the last comparison so
-- rerooting a tree takes effect immediately and the cache stays bounded.
local function related_tree_key(scope, tree)
  if type(tree) ~= "string" then return nil end
  if scope.tree ~= tree then
    scope.root_key = scope.root_key or path_key(scope.root)
    local path, base = path_key(tree), scope.root_key
    local related = path and base and (path == base or path:sub(1, #base + 1) == base .. "/")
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
  local key = path_key(path)
  return not key or key == tree_path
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
        -- Share the limit across the whole tree. On a large scan, caching
        -- late rows could otherwise evict the first rows just before the
        -- next scan reaches them.
        scan.files = scan.files + 1
        keep = scope.matches(path, scan.files > FILE_LIMIT) ~= false
      elseif item.type == "directory" and scope.excluded_directory then
        keep = tree_root(scope, path, tree_path) or scope.excluded_directory(path) ~= true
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
    update_tree("refresh")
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
    local excluded = false
    if node.type == "file" or node.type == "directory" and scope.excluded_directory then
      local path = node:get_id()
      if type(path) ~= "string" then return result end
      if node.type == "directory" then
        local ok, value = pcall(scope.excluded_directory, path)
        excluded = ok and value == true
      else
        -- When filtering, preserve the paths already cached by the scan.
        -- Rendering later rows could otherwise displace them.
        local ok, value = pcall(scope.matches, path, filter_enabled)
        excluded = ok and value == false
      end
      if cached ~= scope or owner ~= package.loaded.scoper then return result end
    end
    -- A predicate may have changed the scope. Decorate only after validation.
    local label = root and options.show_scope ~= false
    if not label and not excluded then return result end
    result = vim.tbl_extend("force", {}, result)
    if label then
      result.text = result.text .. " [scope: " .. tostring(scope.scope or "active") .. "]"
    end
    if excluded then
      local marker = options.marker or "-"
      result.text = (marker ~= "" and marker .. " " or "") .. result.text
      if options.dim ~= false then result.highlight = options.highlight or "NeoTreeDimText" end
    end
    return result
  end
end

function M.setup(opts, options)
  -- Other customizations can retain our hooks even after replacing them.
  setup_id = setup_id + 1
  cancel()
  configured = markers_enabled(options)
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
          update_tree("refresh") -- Restore pruned entries when Scoper is off.
          return
        end
        if enabled == false then return end
        update_tree("redraw")
      end, options.debounce_ms or 100)
    end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", { group = group, callback = cancel })
end

return M
