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

-- Lazy has no public resolver for inherited and function-valued options.
-- Build and init hooks already have the exact spec being configured.
function M.options(spec, list)
  if type(spec) == "string" then spec = M.find(spec, list) end
  if not spec then return {} end
  return require("lazy.core.plugin").values(spec, "opts", false)
end

-- Inspection must never resolve opts just to answer a question. Prefer the
-- table Lazy already merged. Without its cache only the top declaration is
-- visible, which may itself be a function. Neither result is ours to mutate.
function M.peek_options(spec)
  local cache = spec._ and spec._.cache
  if type(cache) == "table" and type(cache.opts) == "table" then return cache.opts, true end
  return spec.opts, false
end

function M.is_loaded(spec)
  return not not (spec._ and spec._.loaded)
end

-- Lazy's automatic install writes *all* installed revisions to the lock,
-- including older checkouts a subsequent :Lazy restore needs to upgrade.
-- The pinned manager has no read-only lock option. Keep both the redirect
-- and its in-memory cache reset here, confined to startup installs.
function M.protect_install_lock()
  local options = require("lazy.core.config").options
  local source = options.lockfile
  if vim.fn.filereadable(source) == 0 then return end
  local lock = require("lazy.manage.lock")
  lock.load()
  local scratch = vim.fn.tempname()
  options.lockfile = scratch
  return function()
    options.lockfile = source
    lock._loaded = false
    vim.fn.delete(scratch)
  end
end

-- The offline installer needs a definitive list. Stop if Lazy cannot report
-- its state, since an existing directory can contain a partial checkout.
function M.missing()
  local specs = assert(M.list(), "Lazy is unavailable")
  assert(#specs > 0, "Lazy reported no plugin specifications")
  local missing = {}
  for _, spec in ipairs(specs) do
    if not spec._.installed then table.insert(missing, spec.name) end
  end
  return missing
end

return M
