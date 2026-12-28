-- Collect the tools requested by this profile before filtering for local
-- prerequisites. Health and offline checks need to distinguish a disabled
-- tool from a requested one that could not be installed.
local M = {}

-- Workspace inspection needs the same baseline as LSP setup without asking
-- Neovim to evaluate disabled or deferred server configurations.
M.clangd_filetypes = { "c", "cpp", "objc", "objcpp", "cuda" }

-- Tombi searches each directory in this order. pyproject.toml is only a
-- candidate until Tombi checks for [tool.tombi].
M.tombi_markers = { ".tombi.toml", "tombi.toml", ".config/tombi.toml", "pyproject.toml" }

M.server_packages = {
  bashls = "bash-language-server",
  lua_ls = "lua-language-server",
  clangd = "clangd",
  pyright = "pyright",
  ruff = "ruff",
  ts_ls = "typescript-language-server",
  rust_analyzer = "rust-analyzer",
  jsonls = "json-lsp",
  yamlls = "yaml-language-server",
  html = "html-lsp",
  cssls = "css-lsp",
  marksman = "marksman",
  tombi = "tombi",
}

local function add_alias(mapping, server, name)
  if type(server) == "string" and server ~= "" and type(name) == "string" and name ~= "" then
    mapping[server] = name
  end
end

-- Offline preflight supplies a strict local read. An unreadable registry
-- must fail the check, while an incomplete one still has our shipped names.
function M.registry_mapping(specs)
  local mapping = vim.tbl_extend("force", {}, M.server_packages)
  for _, spec in ipairs(specs) do
    if type(spec) == "table" and type(spec.neovim) == "table" then
      add_alias(mapping, spec.neovim.lspconfig, spec.name)
    end
  end
  return mapping
end

-- At runtime use only metadata already available. Never activate the
-- deferred LSP bridge to validate a tool profile or trigger a download.
function M.mapping()
  local specs = {}
  local registry = package.loaded["mason-registry"]
  if type(registry) == "table" and type(registry.get_all_package_specs) == "function" then
    local ok, local_specs = pcall(registry.get_all_package_specs)
    if ok and type(local_specs) == "table" then specs = local_specs end
  end
  local mapping = M.registry_mapping(specs)
  local bridge = package.loaded["mason-lspconfig"]
  if type(bridge) == "table" and type(bridge.get_mappings) == "function" then
    local ok, mappings = pcall(bridge.get_mappings)
    local aliases = ok and type(mappings) == "table" and mappings.lspconfig_to_package
    if type(aliases) == "table" then
      for server, name in pairs(aliases) do
        add_alias(mapping, server, name)
      end
    end
  end
  return mapping, #specs > 0
end

function M.option(name, default)
  local value = require("config.settings").get("tools." .. name, default)
  assert(type(value) == "table" and vim.islist(value), "tools." .. name .. " must be a list")
  -- settings.get already isolates the result, including fallback lists.
  return value
end

function M.identity(value)
  assert(type(value) == "string" and value ~= "", "tool name must be a nonempty string")
  local name, version = value:match("^([^@]+)@(.+)$")
  assert(not value:find("@", 1, true) or name, "version pins must use name@version")
  return name or value, version
end

function M.enabled(entry)
  local condition
  if type(entry) == "table" then condition = entry.condition end
  if condition == nil then return true end
  if type(condition) == "boolean" then return condition end
  assert(type(condition) == "function", "tool condition must be a function or boolean")
  local enabled = condition()
  assert(type(enabled) == "boolean", "tool condition must return a boolean")
  return enabled
end

function M.package(entry)
  local name, version = M.identity(type(entry) == "table" and entry[1] or entry)
  if type(entry) == "table" and entry.version ~= nil then
    assert(
      version == nil or version == entry.version,
      "conflicting inline and explicit tool versions for " .. name
    )
    version = entry.version
  end
  assert(
    version == nil or type(version) == "string" and version ~= "",
    "tool version must be a nonempty string"
  )
  if type(entry) == "table" and entry.version_range ~= nil then
    assert(not version, "cannot specify both version and version_range for " .. name)
    assert(
      type(entry.version_range) == "string" and entry.version_range:find("%S"),
      "tool version_range must be a nonempty string"
    )
  end
  return name, version
end

-- Both lists are resolved plugin options BEFORE runtime prerequisite gating.
function M.packages(servers, packages, mapping)
  local overrides = {}
  if servers and #servers > 0 then
    mapping = mapping or M.mapping()
    -- Merge project settings once per resolution, just as LSP setup does.
    local configured = require("config.settings").get("lsp.servers")
    if type(configured) == "table" then overrides = configured end
  end
  local wanted = {}
  local function add(name, version, enabled, source, check, range)
    -- Match the pinned installer's case folding and wildcard spelling.
    if range then range = range:lower():gsub("^x$", "*") end
    local item = wanted[name]
    if item and item.enabled and enabled then
      if item.version ~= version or (item.range and range and item.range ~= range) then
        error("conflicting version requirements for Mason package " .. name)
      end
      -- The pinned installer retains a range when merging a plain entry.
      range = range or item.range
    end
    if not item or enabled then
      local checks = item and item.checks or nil
      -- Preserve distinct readiness gates when several declarations share
      -- a package. They do not affect selection or strict offline preflight.
      if enabled and check then
        checks = checks or {}
        if not vim.tbl_contains(checks, check) then checks[#checks + 1] = check end
      end
      wanted[name] = {
        name = name,
        version = version,
        enabled = enabled,
        source = source,
        checks = checks,
        range = range,
      }
    end
  end
  for _, server in ipairs(servers or {}) do
    local name, version = M.identity(server)
    add(mapping[name] or name, version, overrides[name] ~= false, "server:" .. name)
  end
  for _, entry in ipairs(packages or {}) do
    local name, version = M.package(entry)
    add(
      name,
      version,
      M.enabled(entry),
      "package",
      type(entry) == "table" and entry.install_condition,
      type(entry) == "table" and entry.version_range or nil
    )
  end
  return wanted
end

local function requirements(plugin, list)
  return require("config.plugin_spec").options(plugin, list).ensure_installed or {}
end

local LSP, TOOLS = "mason-lspconfig.nvim", "mason-tool-installer.nvim"

function M.resolved()
  local specs = require("config.plugin_spec")
  local list = specs.list()
  local unavailable = list == nil
  list = list or {}
  return {
    servers = requirements(LSP, list),
    packages = requirements(TOOLS, list),
    parsers = specs.options("nvim-treesitter", list).parsers or {},
  },
    unavailable
end

-- Validate both owners before scheduling installs. Lazy already resolved the
-- current callback's options. Only its peer can contribute a conflicting pin.
function M.validate_installation(kind, opts)
  local current = opts.ensure_installed or {}
  if kind == "servers" then
    -- Resolve peer options before reading the registry. Keep validation and
    -- automatic activation on the same aliases for this setup only.
    local packages = requirements(TOOLS)
    local aliases = M.mapping()
    return M.packages(current, packages, aliases), aliases
  end
  assert(kind == "packages", "invalid tool requirement kind")
  return M.packages(requirements(LSP), current)
end

-- Offline profiles still need their selected parsers in the archive.
function M.parsers_requested(parsers)
  return vim.g.treesitter_auto_install ~= false and #parsers > 0
end

function M.parser_provisioning(parsers)
  return not vim.g.nvim_offline and M.parsers_requested(parsers)
end

-- Mason considers a package directory installed even if its receipt or
-- launchers are gone. Only inspect packages it already claims are present.
-- Health can reuse the package it already inspected for an active install.
-- Keep the first return (and offline diagnostics) stable. The other results
-- distinguish a pin mismatch from an incomplete install without parsing text.
function M.installed_problem(registry, name, version, package_info)
  local ok, problem, kind, launchers = pcall(function()
    local pkg = package_info or registry.get_package(name)
    local bins = {}
    local receipt = pkg:get_receipt():or_else(nil)
    if not receipt then return "missing install receipt" end
    local targets = receipt:get_links().bin or {}
    if not next(targets) and pkg.spec and next(pkg.spec.bin or {}) then
      return "receipt has no launcher links"
    end
    -- One deterministic pass for both health and seed preflight. Inspect
    -- the actual launcher, never a similarly named executable on PATH.
    if next(targets) then
      local root = require("mason.settings").current.install_root_dir
      local install = pkg:get_install_path()
      -- Windows schema 1.0 omitted the extension from the receipt key.
      local old_cmd = vim.fn.has("win32") == 1 and receipt:get_schema_version() == "1.0"
      for key, target in vim.spairs(targets) do
        local entry = old_cmd and (key .. ".cmd") or key
        local bin = vim.fs.joinpath(root, "bin", entry)
        if
          vim.fn.filereadable(bin) == 0
          or vim.fn.filereadable(vim.fs.joinpath(install, target)) == 0
        then
          return "missing launcher or target: " .. entry
        end
        if vim.fn.executable(bin) == 0 then return "launcher is not executable: " .. entry end
        bins[entry] = bin
      end
    end
    if version then
      local actual = receipt:get_installed_package_version()
      if actual ~= version then
        return "installed: " .. (actual or "version unknown"),
          actual and "version" or "unknown",
          bins
      end
    end
    return nil, nil, bins
  end)
  if not ok then return "cannot read installed package: " .. tostring(problem), "incomplete" end
  return problem, kind or (problem and "incomplete"), launchers
end

function M.missing_packages(wanted, registry)
  local missing = {}
  for name, item in pairs(wanted) do
    if item.enabled then
      if not registry.is_installed(name) then
        missing[#missing + 1] = "missing mason " .. name
      else
        local problem = M.installed_problem(registry, name, item.version)
        if problem then
          local label = item.version and (name .. "@" .. item.version) or name
          missing[#missing + 1] = ("missing mason %s (%s)"):format(label, problem)
        end
      end
    end
  end
  table.sort(missing)
  return missing
end

function M.python_policy()
  local settings = require("config.settings")
  local entries = settings.get("tools.servers")
  if entries == nil then
    entries = require("config.plugin_spec").options(LSP).ensure_installed or { "pyright", "ruff" }
  end
  local selected = {}
  for _, entry in ipairs(entries) do
    selected[M.identity(entry)] = true
  end
  local pyright = selected.pyright and settings.get("lsp.servers.pyright") ~= false
  local ruff = selected.ruff and settings.get("lsp.servers.ruff") ~= false
  local opts = settings.get("lsp.python", {})
  assert(type(opts) == "table", "lsp.python must be a table")
  local policy = {
    ruff_hover = opts.ruff_hover == nil and not pyright or opts.ruff_hover == true,
    organize_imports = opts.organize_imports
      or (ruff and "ruff" or pyright and "pyright" or "none"),
    type_checking = opts.type_checking or "basic",
  }
  assert(
    vim.tbl_contains({ "ruff", "pyright", "none" }, policy.organize_imports),
    "invalid lsp.python.organize_imports"
  )
  assert(
    vim.tbl_contains({ "basic", "strict", "off" }, policy.type_checking),
    "invalid lsp.python.type_checking"
  )
  return policy
end

return M
