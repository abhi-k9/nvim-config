-- A Mason source identifies an npm release, but carries no engines.node.
-- Only these exact releases have been checked against published package.json
-- files. A registry update deliberately expires the evidence (see testing.md).
local M = {}
local releases = {
  ["pkg:npm/bash-language-server@5.8.1"] = "20.0.0",
  ["pkg:npm/pyright@1.1.414"] = "14.0.0",
  ["pkg:npm/typescript-language-server@6.1.0"] = "22.22.2",
  ["pkg:npm/yaml-language-server@2.0.0"] = "22.13.0",
  ["pkg:npm/%40fsouza/prettierd@0.29.0"] = "22.0.0",
}

function M.source(pkg)
  local id = pkg and pkg.spec and pkg.spec.source and pkg.spec.source.id
  if type(id) == "string" and vim.startswith(id, "pkg:npm/") then return id end
end

function M.minimum(id, pin, range)
  -- install_condition receives a name, not the installer's resolved range.
  if not id or range then return end
  if pin then
    local base = id:match("^(pkg:npm/.-@)[^@]+$")
    if not base then return end
    id = base .. pin
  end
  return releases[id]
end

-- A copied installation can predate the local registry. Never substitute a
-- newer release's floor for its own manifest, even when the latter is absent.
function M.installed(pkg, id)
  local name = id:match("^pkg:npm/(.-)@[^@]+$")
  if not name or not pkg.get_install_path then return end
  name = name:gsub("^%%40", "@")
  if not (name:match("^@[%w_-][%w_.-]*/[%w_-][%w_.-]*$") or name:match("^[%w_-][%w_.-]*$")) then
    return
  end
  local path = vim.fs.joinpath(pkg:get_install_path(), "node_modules", name, "package.json")
  local stat = vim.uv.fs_stat(path)
  if not stat or stat.type ~= "file" or stat.size > 65536 then return end
  local file = io.open(path, "rb")
  if not file then return end
  local contents = file:read(65537)
  file:close()
  if not contents or #contents > 65536 then return end
  local ok, data = pcall(vim.json.decode, contents)
  if not ok or type(data) ~= "table" or data.name ~= name then return end
  local engine = type(data.engines) == "table" and data.engines.node
  if type(engine) ~= "string" then return end
  local floor = engine:match("^>=%s*(%d+%.%d+%.%d+)$") or engine:match("^>=%s*(%d+)$")
  if floor and #floor <= 24 then return floor:find("%.") and floor or floor .. ".0.0" end
end

-- Prereleases, vendor suffixes and failed probes are inconclusive. Never echo
-- unrecognized shim output or infer compatibility from its first digits.
function M.version(result)
  local raw = result and result.ok and result.version
  if raw and #raw <= 25 then return raw:match("^v?(%d+%.%d+%.%d+)$") end
end

-- Unknown inputs are advisory. Installation and health must agree on what
-- constitutes positive evidence of an incompatible release.
function M.shortfall(version, minimum)
  if version and minimum and vim.version.lt(version, minimum) then
    return "Node.js >= " .. minimum .. " (found " .. version .. ")"
  end
end

-- Share one bounded probe across pending packages in a burst. Keep the
-- snapshot local to this installer setup. Shims can switch versions in place,
-- so even an unchanged executable expires quickly. Health always starts fresh.
function M.current(cache)
  local path = vim.fn.exepath("node")
  local stat = vim.uv.fs_stat(path)
  if not stat then
    cache.key = nil
    return
  end
  local key = { path, vim.env.PATH, vim.fn.getcwd(), stat.ino, stat.mtime }
  if not vim.deep_equal(key, cache.key) or vim.uv.hrtime() >= cache.expires then
    local probes = require("config.health_probes").new()
    local result = probes.request("node")
    probes.run()
    cache.version = M.version(result)
    cache.key, cache.expires = key, vim.uv.hrtime() + 2e9
  end
  return cache.version
end

return M
