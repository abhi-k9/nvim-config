-- Check prerequisites before starting automatic installs and builds.
-- Save skipped steps for :checkhealth config. Users can still request an
-- install explicitly. See tool_intent.lua for the original tool selection.
local util = require("config.util")
local M = {}
local skipped, msvc = {}, nil
local assigned_cc, previous_cc
local msvc_key

local function setting(path, default)
  return require("config.settings").get(path, default)
end

local function have(bin)
  return vim.fn.executable(bin) == 1
end

local function any(bins, probe)
  probe = probe or have
  for _, bin in ipairs(bins) do
    if probe(bin) then return true end
  end
  return false
end

function M.record(name, missing)
  skipped[name] = #missing > 0 and table.concat(missing, ", ") or nil
  return #missing == 0
end

function M.skipped()
  return vim.deepcopy(skipped)
end

-- These discovery commands can be absent or hang. A failed probe leaves
-- automatic provisioning off and keeps explicit user commands available.
local function probe_command(argv)
  local ok, result = pcall(function()
    return vim.system(argv, { text = true }):wait(1500)
  end)
  if ok and util.process_ok(result) then return result end
end

-- tree-sitter discovers MSVC without a Developer Prompt. Cache only this
-- expensive probe; installing Build Tools takes a restart to be discovered.
function M.msvc_install_path()
  if vim.fn.has("win32") == 0 then return nil end
  local vswhere = setting(
    "tools.executables.vswhere",
    (vim.env["ProgramFiles(x86)"] or "C:\\Program Files (x86)")
      .. "\\Microsoft Visual Studio\\Installer\\vswhere.exe"
  )
  if msvc_key == vswhere and msvc ~= nil then return msvc or nil end
  msvc_key, msvc = vswhere, false
  if not have(vswhere) then return nil end
  local result = probe_command({
    vswhere,
    "-latest",
    "-products",
    "*",
    "-requires",
    "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
    "-property",
    "installationPath",
  })
  if result then
    local path = (result.stdout or ""):match("([^\r\n]+)")
    if path and path:match("%S") then msvc = path:gsub("%s+$", "") end
  end
  return msvc or nil
end

-- tree-sitter and CMake consume CC; the Unix sorter Makefile does too.
-- Windows' sorter Makefile hard-codes gcc, so an explicit different compiler
-- selects CMake (or the user's explicit build command) instead.
function M.configure_build_environment()
  local compiler = setting("tools.executables.compiler")
  local available = type(compiler) == "string" and have(compiler)
  if available then
    if assigned_cc == nil or vim.env.CC ~= assigned_cc then previous_cc = vim.env.CC end
    vim.env.CC, assigned_cc = compiler, compiler
  elseif assigned_cc ~= nil then
    -- A project overlay must not leave its compiler behind in the next
    -- project. Preserve an intervening environment change by its owner.
    if vim.env.CC == assigned_cc then vim.env.CC = previous_cc end
    assigned_cc, previous_cc = nil, nil
  end
  return compiler, available
end

-- Reuse the probe that reconciled CC for this decision only. Resolve an
-- inherited CC after restoring the environment from any previous project.
local function selected_compiler()
  local compiler, available = M.configure_build_environment()
  if compiler ~= nil then return compiler, available end
  local inherited = vim.env.CC
  return inherited, inherited ~= nil and have(inherited)
end

local function default_compiler()
  return any({ "cc", "clang", "gcc", "cl" }) or M.msvc_install_path() ~= nil
end

function M.compiler()
  local explicit, available = selected_compiler()
  if explicit then return available end
  return default_compiler()
end

function M.parsers_ready()
  local missing = {}
  for _, bin in ipairs({ "tree-sitter", "curl", "tar" }) do
    if not have(bin) then missing[#missing + 1] = bin end
  end
  if not M.compiler() then missing[#missing + 1] = "C compiler" end
  return M.record("Treesitter automatic parser installation", missing)
end

function M.native_sorter_build()
  local explicit, available = selected_compiler()
  local override = setting("tools.native_sorter_build")
  if override ~= nil then
    assert(
      override == false or type(override) == "string" or type(override) == "function",
      "tools.native_sorter_build must be false, a command or build function"
    )
    return override
  end
  -- These build backends generate shell/Make/CMake command text later. An
  -- executable pathname is data; do not let its characters become syntax.
  if type(explicit) == "string" and explicit:find("[;&|<>$`\"'!(){}%[%]*?%%^\r\n]") then
    M.record(
      "Telescope native sorter build",
      { "compiler path supported by native build backends" }
    )
    return false
  end
  if explicit and available and have("cmake") then
    -- CMAKE_C_COMPILER is a single argv element, including spaces. Passing
    -- it through Make's unquoted $(CC) recipe would split a valid path.
    M.record("Telescope native sorter build", {})
    return function(plugin)
      for _, args in ipairs({
        {
          "cmake",
          "-S.",
          "-Bbuild",
          "-DCMAKE_BUILD_TYPE=Release",
          "-DCMAKE_C_COMPILER=" .. explicit,
        },
        { "cmake", "--build", "build", "--config", "Release", "--target", "install" },
      }) do
        local result = vim.system(args, { cwd = plugin.dir, text = true }):wait()
        if not util.process_ok(result) then
          local output = result.stderr ~= "" and result.stderr or result.stdout or ""
          error(
            ("CMake failed (exit %d, signal %d): %s"):format(result.code, result.signal, output)
          )
        end
      end
    end
  end
  if
    have("make")
    and (
      vim.fn.has("win32") == 1 and not explicit and have("gcc")
      or vim.fn.has("win32") == 0
        and (explicit and available and not explicit:find("%s") or not explicit and have("cc"))
    )
  then
    M.record("Telescope native sorter build", {})
    return "make"
  end
  if not explicit and have("cmake") and default_compiler() then
    M.record("Telescope native sorter build", {})
    return "cmake -S. -Bbuild -DCMAKE_BUILD_TYPE=Release && cmake --build build --config Release --target install"
  end
  M.record("Telescope native sorter build", { "make + its C compiler, or cmake + a C toolchain" })
  return false
end

function M.blink_implementation()
  local missing = {}
  local os = vim.uv.os_uname().sysname
  local checksum = vim.fn.has("win32") == 1 and "certutil"
    or os == "Darwin" and "shasum"
    or os == "OpenBSD" and "sha256"
    or "sha256sum"
  for _, bin in ipairs({ "curl", checksum }) do
    if not have(bin) then missing[#missing + 1] = bin end
  end
  return M.record("Blink native fuzzy matcher (using Lua fallback)", missing)
      and "prefer_rust_with_warning"
    or "lua"
end

-- Keep installer classification and exact release evidence together.
-- The offline audit reads these literal rows. A registry change expires
-- the minimum automatically. false means there is no declared minimum.
local npm, releases = {}, {}
local function review_npm(id, minimum, ...)
  if minimum then releases[id] = minimum end
  for i = 1, select("#", ...) do
    npm[select(i, ...)] = true
  end
end

-- stylua: ignore start
-- audit: npm
review_npm("pkg:npm/bash-language-server@5.8.1", "20.0.0", "bash-language-server")
review_npm("pkg:npm/pyright@1.1.414", "14.0.0", "pyright")
review_npm("pkg:npm/typescript-language-server@6.1.0", "22.22.2", "typescript-language-server")
review_npm("pkg:npm/yaml-language-server@2.0.0", "22.13.0", "yaml-language-server")
review_npm("pkg:npm/%40fsouza/prettierd@0.29.0", "22.0.0", "prettierd")
review_npm("pkg:npm/vscode-langservers-extracted@4.10.0", false, "css-lsp", "html-lsp", "json-lsp")
-- audit: end
-- stylua: ignore end

-- The debugger ships as a VSIX. Running it needs Node but installing it
-- does not need npm. Its historical extension range is advisory.
local node_runtime = {
  ["bash-debug-adapter"] = "pkg:github/rogalmic/vscode-bash-debug@untagged-438733f35feb8659d939",
}

function M.node_minimum(id, pin, range)
  -- install_condition receives a name, not the installer's resolved range.
  if not id or range then return end
  if pin then
    local base = id:match("^(pkg:npm/.-@)[^@]+$")
    if not base then return end
    id = base .. pin
  end
  return releases[id]
end

function M.uses_npm(package)
  return npm[package] == true
end

function M.uses_node(package)
  return M.uses_npm(package) or node_runtime[package] ~= nil
end

-- This directory may contain either App Installer shortcuts or working Python
-- aliases. Its location alone does not establish that an interpreter is usable.
function M.is_windows_store_alias(path)
  return vim.fn.has("win32") == 1
    and path:gsub("\\", "/"):lower():find("/microsoft/windowsapps/", 1, true) ~= nil
end

-- Keep only the current resolution of each PATH candidate. A Store alias
-- can run Python without providing the modules needed to install packages.
local python_cache, python_search_path = {}, nil
local function python_checks(bin, probe)
  -- An environment can lose both commands, or the first one can succeed
  -- before we reach the second. Invalidate both on every PATH transition.
  local search_path = vim.env.PATH
  if python_search_path ~= search_path then
    python_cache, python_search_path = {}, search_path
  end
  if not probe(bin) then
    python_cache[bin] = nil
    return
  end
  local path = vim.fn.exepath(bin)
  local checks = python_cache[bin]
  if not checks or checks.path ~= path then
    checks = { path = path }
    if bin == "python" or bin == "python3" then python_cache[bin] = checks end
  end
  return checks
end

function M.python_path(bin)
  local checks = python_checks(bin, have)
  if not checks or checks.path == "" then return nil end
  local path = checks.path
  if not M.is_windows_store_alias(path) then return path end
  if checks.is_python3 == nil then
    -- Arguments make an uninstalled shortcut fail without opening the Store.
    local result = probe_command({ path, "--version" })
    local output = result and ((result.stdout or "") .. (result.stderr or "")) or ""
    checks.is_python3 = output:match("^Python 3%.") ~= nil
  end
  return checks.is_python3 and path or nil
end

function M.python_candidates()
  -- Mason and the debugger share PATH order. Only the latter can use a
  -- project interpreter in place of these commands.
  return vim.fn.has("win32") == 1 and { "python", "python3" } or { "python3", "python" }
end

M.python_check = "import sys, venv, ensurepip; assert sys.version_info.major == 3"

local function python(probe)
  for _, bin in ipairs(M.python_candidates()) do
    local checks = python_checks(bin, probe)
    if checks then
      if checks.can_install == nil then
        checks.can_install = probe_command({ bin, "-c", M.python_check }) ~= nil
      end
      if checks.can_install then return true end
    end
  end
  return false
end

function M.runtime_missing(package, probe, npm_source)
  probe = probe or have
  local missing = {}
  if (npm_source or M.uses_node(package)) and not probe("node") then
    missing[#missing + 1] = "node"
  end
  if package == "rust-analyzer" then
    for _, bin in ipairs({ "cargo", "rustc" }) do
      if not probe(bin) then missing[#missing + 1] = bin end
    end
  end
  return missing
end

function M.mason_downloaders()
  return vim.fn.has("win32") == 1 and { "curl", "wget", "pwsh", "powershell" } or { "curl", "wget" }
end

function M.mason_download_ready(probe)
  return any(M.mason_downloaders(), probe)
end

function M.uses_python(package)
  return package == "clang-format" or package == "debugpy"
end

-- A health run supplies its own bounded Python probe and consumes the reasons
-- directly. Only the installer should update the history of skipped work.
function M.install_missing(package, probe, inspect_python, npm_source)
  probe = probe or have
  local missing = M.runtime_missing(package, probe, npm_source)
  local windows = vim.fn.has("win32") == 1
  if not M.mason_download_ready(probe) then
    missing[#missing + 1] = table.concat(M.mason_downloaders(), "/")
  end
  if (npm_source or M.uses_npm(package)) and not probe("npm") then missing[#missing + 1] = "npm" end
  if M.uses_python(package) and not (inspect_python or python)(probe) then
    missing[#missing + 1] = "Python 3 with venv/ensurepip"
  end
  -- The configured Mason packages use these prebuilt archive formats.
  -- npm and pip extract their own payloads; standalone shfmt/marksman need no extractor.
  local archives = {
    ["lua-language-server"] = windows and "zip" or "tar",
    clangd = "zip",
    stylua = "zip",
    codelldb = "zip",
    cpptools = "zip",
    ["bash-debug-adapter"] = "zip",
    ruff = windows and "zip" or "tar",
    shellcheck = "tar",
    ["rust-analyzer"] = windows and "zip" or "gzip",
    tombi = windows and "zip" or "tar",
  }
  local archive = archives[package]
  if
    archive == "zip"
    and not (windows and any({ "pwsh", "powershell" }, probe) or not windows and probe("unzip"))
  then
    missing[#missing + 1] = windows and "PowerShell (ZIP extraction)" or "unzip"
  elseif archive == "tar" and not any({ "tar", "gtar" }, probe) then
    missing[#missing + 1] = "tar"
  elseif archive == "gzip" and not probe("gzip") then
    missing[#missing + 1] = "gzip"
  end
  return missing
end

function M.install_supported(name, probe, entry, node_cache)
  -- Only the tool installer calls this after registry refresh and its own
  -- version decision. The LSP bridge runs before refresh on FileType and
  -- cannot distinguish pending work here. Its engine checks stay in health.
  local source, node
  local registry = package.loaded["mason-registry"]
  if entry and registry and registry.get_package then
    local ok, pkg = pcall(registry.get_package, name)
    if ok then
      node = require("config.node")
      source = node.source(pkg)
    end
  end
  local missing = M.install_missing(name, probe, nil, source)
  if source and #missing == 0 then
    local minimum = M.node_minimum(source, entry.version, entry.version_range)
    if minimum then missing[1] = node.shortfall(node.current(node_cache), minimum) end
  end
  return M.record("Mason install: " .. name, missing)
end

function M.configure_servers(opts, aliases)
  opts = vim.deepcopy(opts)
  local intent = require("config.tool_intent")
  local servers = aliases or intent.mapping()
  -- Installation and automatic activation share prerequisites. Snapshot
  -- successful and failed PATH lookups only for this reconciliation. A later
  -- call must see newly installed tools and changed project overrides.
  local overrides = setting("lsp.servers", {})
  local checked = {}
  local function probe(bin)
    if checked[bin] == nil then checked[bin] = have(bin) end
    return checked[bin]
  end
  local installs, selected = {}, {}
  for _, server in ipairs(opts.ensure_installed or {}) do
    -- mason-lspconfig accepts server@version; keep the requested pin while
    -- checking the same prerequisites as the unversioned server.
    local name = intent.identity(server)
    selected[name] = overrides[name] ~= false
    if selected[name] and M.install_supported(servers[name] or name, probe) then
      installs[#installs + 1] = server
    end
  end
  opts.ensure_installed = installs
  -- This gates installed servers too: a copied Mason wrapper may still exist
  -- after its Node/Rust runtime disappears. Preserve user exclusions.
  if opts.automatic_enable == false then return opts end
  local automatic = opts.automatic_enable
  local allowed = type(automatic) == "table" and vim.islist(automatic) and automatic or nil
  if not allowed then
    if type(automatic) ~= "table" then automatic = {} end
    automatic.exclude = automatic.exclude or {}
    opts.automatic_enable = automatic
  end
  local function exclude(name)
    if allowed then
      for i = #allowed, 1, -1 do
        if allowed[i] == name then table.remove(allowed, i) end
      end
    elseif not vim.tbl_contains(automatic.exclude, name) then
      automatic.exclude[#automatic.exclude + 1] = name
    end
  end
  for server, package in pairs(servers) do
    local missing = M.runtime_missing(package, probe)
    if selected[server] then M.record("LSP runtime: " .. server, missing) end
    if #missing > 0 then exclude(server) end
  end
  for name, override in pairs(overrides) do
    if override == false then exclude(name) end
  end
  return opts
end

function M.python_formatters()
  local policy = require("config.tool_intent").python_policy()
  local result = { "ruff_format" }
  if policy.organize_imports == "ruff" then result[#result + 1] = "ruff_organize_imports" end
  return result
end

function M.formatters(defaults)
  for ft, value in pairs(setting("tools.formatters", {})) do
    assert(type(value) == "table", "tools.formatters values must be formatter lists")
    defaults[ft] = vim.deepcopy(value)
  end
  return defaults
end

-- CC is process-wide, so reconcile synchronously when project identity
-- changes, before a terminal/LSP/task can inherit a previous project's value.
vim.api.nvim_create_autocmd("DirChanged", {
  group = vim.api.nvim_create_augroup("user_tooling_environment", { clear = true }),
  pattern = "global",
  callback = function()
    require("config.tooling").configure_build_environment()
  end,
})

return M
