-- Read one snapshot of the configured profile. A package directory, a valid
-- receipt and a command found on PATH answer three different questions.
local M = {}
local intent = require("config.tool_intent")
local tools = require("config.tooling")
local node = require("config.node")
local h = vim.health

local function mason_path()
  local settings = package.loaded["mason.settings"]
  local root = settings and settings.current.install_root_dir or vim.fn.stdpath("data") .. "/mason"
  local function normalize(p)
    p = vim.fs.normalize(p, { plain = true })
    return vim.fn.has("win32") == 1 and p:lower() or p
  end
  local prefix = normalize(root) .. "/"
  local real = normalize(vim.uv.fs_realpath(root) or root) .. "/"
  return function(path)
    return vim.startswith(normalize(path), prefix)
      or vim.startswith(normalize(vim.uv.fs_realpath(path) or path), real)
  end
end

-- Prefer the command actually used by the server/adapter over helper tools
-- shipped in the same package. Local registry specs cover custom packages.
local commands = {
  pyright = "pyright-langserver",
  ["json-lsp"] = "vscode-json-language-server",
  ["html-lsp"] = "vscode-html-language-server",
  ["css-lsp"] = "vscode-css-language-server",
  cpptools = "OpenDebugAD7",
  debugpy = "debugpy-adapter",
}

local function external(name, pkg, mason_root)
  local bins = pkg and pkg.spec and pkg.spec.bin or {}
  local candidates = vim.tbl_keys(bins)
  table.sort(candidates)
  if commands[name] or bins[name] or #candidates == 0 then
    candidates = { commands[name] or name }
  end
  for _, bin in ipairs(candidates) do
    local path = vim.fn.exepath(bin)
    if path ~= "" and not mason_root(path) then return path end
  end
end

local function inspect(item, registry, mapping, in_mason)
  if not item.enabled then return "disabled" end
  local name = item.name
  local known, pkg = pcall(registry.get_package, name)
  if not known then pkg = nil end
  item.npm = node.source(pkg)
  item.target = tools.node_minimum(item.npm, item.version, item.range)
  -- Only a live handle in this process proves an install is in progress.
  -- Staging files and incomplete receipts can also survive a crash.
  if pkg and pkg.is_installing and pkg:is_installing() then return "installing" end
  item.external = external(name, pkg, in_mason)
  -- Mason can synthesize a package from a receipt after the registry
  -- entry vanishes. That supports local inspection, not reinstallation.
  item.metadata = pkg ~= nil
  if pkg and pkg.registry and pkg.registry.serialize then
    local ok, source = pcall(pkg.registry.serialize, pkg.registry)
    item.metadata = ok and type(source) == "table" and source.proto ~= nil
  end
  local server = item.source:match("^server:(.+)$")
  if server and not mapping[server] and not pkg then return "unknown server alias" end
  if not registry.is_installed then return "unknown installation status" end
  local ok, installed = pcall(registry.is_installed, name)
  if not ok or type(installed) ~= "boolean" then return "unknown installation status" end
  if not installed then return "missing" end
  if not pkg then return "installed directory, receipt unverified" end

  if item.npm then
    item.installed = true
    item.runtime_minimum = node.installed(pkg, item.npm)
  end
  local problem, kind, bins = intent.installed_problem(registry, name, item.version, pkg)
  if problem then
    item.detail = problem
    if kind == "version" then return "incorrect version" end
    if kind == "unknown" then return "pinned version unverified" end
    return "incomplete"
  end
  if not next(bins) then
    if pkg.spec and next(pkg.spec.bin or {}) then
      item.detail = "receipt has no launcher links"
      return "incomplete"
    end
    return "installed, no launcher declared"
  end
  local entries = vim.tbl_keys(bins)
  table.sort(entries)
  for _, entry in ipairs(entries) do
    if vim.fn.executable(bins[entry]) == 0 then
      item.detail = "launcher is not executable: " .. entry
      return "incomplete"
    end
  end
  return "installed"
end

function M.collect(declared)
  local registry = package.loaded["mason-registry"] or {}
  local mapping, aliases = {}, true
  if #declared.servers > 0 then
    mapping, aliases = intent.mapping()
  end
  local wanted = intent.packages(declared.servers, declared.packages, mapping)
  local profile = { items = {}, selected = {} }
  local in_mason = mason_path()
  local names = vim.tbl_keys(wanted)
  table.sort(names)
  for _, name in ipairs(names) do
    local item = wanted[name]
    profile.items[#profile.items + 1] = item
    item.label = item.version and (name .. "@" .. item.version) or name
    local ok, state = pcall(inspect, item, registry, mapping, in_mason)
    item.state = ok and state or "unknown installation status"
    if not ok then item.metadata = false end
    if item.enabled then
      profile.selected[name] = true
      profile.node = profile.node or item.npm ~= nil or tools.uses_node(name)
      profile.python = profile.python or tools.uses_python(name)
      if item.metadata == false or (not aliases and item.source:match("^server:")) then
        profile.metadata_missing = true
      end
      if
        item.state == "missing"
        or item.state == "incomplete"
        or item.state == "incorrect version"
      then
        for _, check in ipairs(item.checks or {}) do
          local valid, allowed = pcall(check, name)
          if not valid or type(allowed) ~= "boolean" then
            item.veto = "install_condition failed"
          elseif not allowed then
            item.veto = "Install blocked by install_condition"
          end
          if item.veto then break end
        end
        item.pending = not item.veto
        if item.pending then
          profile.downloads = true
          profile.needs_python = profile.needs_python or tools.uses_python(name)
        end
      end
    end
  end
  return profile
end

-- Describe Mason installations separately from a project's PATH wrappers.
-- An update can require a newer runtime while the installed release works.
function M.report_node(profile, result, have)
  local version = node.version(result)
  local below, known, unknown = {}, {}, {}
  local npm, pending
  for _, item in ipairs(profile.items) do
    if item.enabled and (item.npm or tools.uses_node(item.name)) then
      if item.npm or tools.uses_npm(item.name) then
        npm = true
        pending = pending or item.pending
      end
      -- Keep both decisions on this report's snapshot for the Mason rows.
      -- Only the target affects the advice about a pending installation.
      item.runtime_issue = node.shortfall(version, item.runtime_minimum)
      item.target_issue = node.shortfall(version, item.target)
      local function describe(label, minimum, incompatible)
        if not minimum then
          table.insert(unknown, label)
        else
          table.insert(incompatible and below or known, label .. " >= " .. minimum)
        end
      end
      if item.installed then
        describe(item.name .. " (installed)", item.runtime_minimum, item.runtime_issue)
        if item.target and item.target ~= item.runtime_minimum then
          describe(item.label .. " (target)", item.target, item.target_issue)
        end
      else
        describe(item.label, item.target, item.target_issue)
      end
    end
  end
  local advice = {
    "For the default tools use Node.js 24 LTS on Neovim's PATH. Restart and run :checkhealth config.",
  }
  if not result then
    h.warn("Node.js missing on PATH.", advice)
  elseif not version then
    h.warn("Node.js found, version unavailable. Check node --version in the launching shell.")
  elseif #below > 0 then
    h.warn(
      "Node.js " .. version .. " is below declared requirements for " .. table.concat(below, ", "),
      advice
    )
  else
    h.ok("Node.js " .. version)
  end
  if #known > 0 then h.info("Mason Node.js requirements: " .. table.concat(known, ", ")) end
  if #unknown > 0 then
    h.info(
      "Node.js requirement unknown or unsupported for "
        .. table.concat(unknown, ", ")
        .. ". Check the selected release or local command."
    )
  end
  if npm then
    if have("npm") then
      h.info("npm available for Mason installs and updates.")
    elseif pending then
      h.warn(
        "npm missing on PATH. Install npm for pending npm packages. Existing launchers can still run with Node.js."
      )
    else
      h.info("npm missing. Only needed to install or update npm packages.")
    end
  end
end

function M.report(profile, have, python_ready)
  if #profile.items == 0 then
    h.info("No Mason requirements selected.")
    return
  end
  local external_found, blocked
  for _, item in ipairs(profile.items) do
    local state, name = item.state, item.name
    local line = item.label .. " — " .. state
    if item.detail then line = line .. " (" .. item.detail .. ")" end
    if state == "disabled" then
      h.info("Intentionally disabled Mason package: " .. item.label)
    elseif state == "installing" then
      h.info(line .. " in this editor. Wait for :Mason to finish and check again.")
    else
      if item.external then
        line = line .. ". External executable on PATH: " .. item.external
        external_found = true
      end
      if item.metadata == false then line = line .. ". Registry metadata unavailable" end
      local missing = item.pending and tools.install_missing(name, have, python_ready, item.npm)
        or tools.runtime_missing(name, have, item.npm)
      -- The language runtimes section already groups missing Node/npm.
      local other = vim.tbl_filter(function(bin)
        return bin ~= "node" and bin ~= "npm"
      end, missing)
      if #other > 0 then
        line = line
          .. (item.pending and ". Install blocked, missing " or ". Runtime missing ")
          .. table.concat(other, ", ")
        blocked = true
      end
      if item.runtime_issue then
        line = line .. ". Installed release requires " .. item.runtime_issue
      end
      if item.veto then
        h.warn(line .. ". " .. item.veto .. ". Review tools.packages in your local settings.")
      elseif item.pending then
        if item.target_issue then
          line = line .. ". Select " .. item.target_issue .. " before installing"
        elseif item.metadata and not vim.g.nvim_offline then
          local force = state == "missing" and "" or "--force "
          line = line
            .. ". "
            .. (#missing > 0 and "After fixing prerequisites, run " or "Run ")
            .. ":MasonInstall "
            .. force
            .. item.label
        end
        h.warn(line)
      elseif item.runtime_issue then
        h.warn(line)
      elseif item.installed and item.target_issue then
        if item.runtime_minimum then
          line = line .. ". Installed release meets its Node.js minimum"
        end
        h.info(line .. ". Select " .. item.target_issue .. " before updating")
      elseif #other > 0 or state:find("unknown", 1, true) or state:find("unverified", 1, true) then
        h.warn(line)
      elseif state == "installed" and #missing == 0 then
        h.ok(line .. " (receipt and launchers checked)")
      else
        h.info(line)
      end
    end
  end
  if profile.downloads and vim.g.nvim_offline then
    h.info("For missing or incomplete packages, see :ConfigHelp offline.")
  end
  if external_found then
    h.info(
      "PATH tools can serve compatible clients. They do not satisfy Mason pins or offline seed requirements. Debug adapters may require Mason paths."
    )
  end
  if profile.metadata_missing then
    h.warn("Local Mason registry metadata is unavailable or incomplete.", {
      "When online, run :MasonUpdate, verify names in :Mason and repeat :checkhealth config.",
      "For a disconnected installation, see :ConfigHelp offline.",
    })
  end
  if blocked then
    h.info(
      "Install the listed prerequisites on PATH and restart Neovim. "
        .. (
          vim.fn.has("win32") == 1 and "Check Get-Command in PowerShell."
          or "Check command -v in the launching shell."
        )
    )
  end
end

return M
