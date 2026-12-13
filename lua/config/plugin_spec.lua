-- Keep manager metadata out of individual features. Reading optional
-- integrations must work before setup and after a failed bootstrap.
local M = {}

function M.find(name)
  local lazy = package.loaded.lazy
  if type(lazy) ~= "table" or type(lazy.plugins) ~= "function" then return end
  for _, spec in ipairs(lazy.plugins()) do
    if spec.name == name then return spec end
  end
end

-- Lazy has no public resolver for inherited and function-valued options.
-- Build and init hooks already have the exact spec being configured.
function M.options(spec)
  if type(spec) == "string" then spec = M.find(spec) end
  if not spec then return {} end
  return require("lazy.core.plugin").values(spec, "opts", false)
end

-- Unlike optional help, offline preflight must fail if it cannot inspect
-- the installation. Directory existence alone misses incomplete checkouts.
function M.missing()
  local lazy = assert(package.loaded.lazy, "Lazy is unavailable")
  local specs = lazy.plugins()
  assert(#specs > 0, "Lazy reported no plugin specifications")
  local missing = {}
  for _, spec in ipairs(specs) do
    if not spec._.installed then table.insert(missing, spec.name) end
  end
  return missing
end

return M
