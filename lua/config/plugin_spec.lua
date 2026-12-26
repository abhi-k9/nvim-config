-- Inspect Lazy's plugin definitions without starting the manager.
-- Callers can ask about optional integrations during startup or recovery.
local M = {}

-- Lazy replays FileType for scratch buffers. Exclude only the health report:
-- its final setfiletype would otherwise start the bridge and refresh Mason.
-- The autocmd glob begins with a negative lookahead for the exact filetype.
function M.lsp_events()
  return { "BufReadPre", "BufNewFile", [[FileType \(checkhealth$\)\@!*]] }
end

-- A caller inspecting several plugins can share one list for that operation.
-- Do not cache it across setup, Lazy reloads or configuration changes.
function M.list()
  local lazy = package.loaded.lazy
  if type(lazy) ~= "table" or type(lazy.plugins) ~= "function" then return end
  return lazy.plugins()
end

function M.find(name, list)
  for _, spec in ipairs(list or M.list() or {}) do
    if spec.name == name then return spec end
  end
end

-- Older managers synthesize commands through __index. Only use real public
-- functions, including when inspection runs during setup or recovery.
local function capability(key)
  local lazy = package.loaded.lazy
  if type(lazy) == "table" then return rawget(lazy, key) end
end

function M.options(spec, list)
  if type(spec) == "string" then spec = M.find(spec, list) end
  if not spec then return {} end
  local resolve = capability("plugin_opts")
  if resolve then return resolve(spec) or {} end
  return type(spec.opts) == "table" and spec.opts or {}
end

function M.peek_options(spec)
  local resolve = capability("plugin_opts")
  local cached = resolve and resolve(spec, { peek = true })
  if cached then return cached, true end
  return spec.opts, false
end

function M.is_loaded(spec)
  local inspect = capability("plugin_state")
  local state = inspect and inspect(spec)
  return state and state.loaded or false
end

-- A missing manager, a failed build or an incomplete checkout must never
-- certify an offline kit. Read a fresh inventory on each inspection.
function M.missing()
  local specs = assert(M.list(), "Lazy is unavailable")
  assert(#specs > 0, "Lazy reported no plugin specifications")
  local inspect = assert(capability("plugin_state"), "Install the matching lazy.nvim revision")
  local missing = {}
  for _, spec in ipairs(specs) do
    local state = assert(inspect(spec), "Unknown plugin state for " .. spec.name)
    assert(not state.has_errors, "Plugin operation failed for " .. spec.name)
    if not state.installed then table.insert(missing, spec.name) end
  end
  return missing
end

return M
