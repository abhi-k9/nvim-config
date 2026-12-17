-- Windows Mason exposes clangd.cmd, but Scoper deliberately searches only
-- absolute PATH entries for native executables outside the project. Supply
-- the actual package directory at Mason's position in the server's PATH.
-- Never execute a batch file or change PATH for Neovim or its other jobs.
local M = {}
local registry = require("mason-registry")
local settings = require("mason.settings")
local util = require("config.util")

local function inside(path, root)
  local real, parent = vim.uv.fs_realpath(path), vim.uv.fs_realpath(root)
  if not real or not parent then return false end
  return vim.startswith(real:gsub("\\", "/"):lower(), parent:gsub("\\", "/"):lower() .. "/")
end

local function native_dir(root)
  local bin = vim.fs.joinpath(root, "bin")
  if vim.fn.filereadable(bin .. "/clangd.cmd") ~= 1 then return end
  local pkg = registry.get_package("clangd")
  local receipt = pkg:get_receipt():or_else(nil)
  if not receipt then return end
  local links = receipt:get_links().bin
  -- Schema 1.0 recorded the launcher without the .cmd suffix.
  local target = links["clangd.cmd"] or links.clangd
  if type(target) ~= "string" then return end
  target = target:gsub("\\", "/")
  if
    target:find('[:;"]')
    or target:sub(1, 1) == "/"
    or ("/" .. target):find("/../", 1, true)
    or vim.fs.basename(target):lower() ~= "clangd.exe"
  then
    return
  end
  local install = pkg:get_install_path()
  local exe = vim.fs.joinpath(install, target)
  if exe:find('[;"]') or not inside(install, root) or not inside(exe, install) then return end
  return vim.fs.dirname(exe)
end

local function server_path(path)
  local root = settings.current.install_root_dir
  local bin = vim.fs.joinpath(root, "bin")
  local parts = vim.split(path, ";", { plain = true })
  for i, part in ipairs(parts) do
    if util.same_directory_path(bin, (part:gsub('^"(.*)"$', "%1"))) then
      local dir = native_dir(root)
      if not dir then return end
      table.insert(parts, i + 1, dir)
      return table.concat(parts, ";")
    end
  end
end

local owned
local function refresh()
  local env = (vim.lsp.config.clangd or {}).cmd_env or {}
  -- Never replace an explicit server PATH, even on a later package update.
  for key, value in pairs(env) do
    if key:lower() == "path" and value ~= owned then return end
  end
  local path = vim.env.PATH or ""
  local ok, updated = pcall(server_path, path)
  -- A missing, damaged or removed package leaves native LLVM discovery intact.
  local next_path = ok and updated or (owned and path)
  if next_path and next_path ~= owned then
    vim.lsp.config("clangd", { cmd_env = { PATH = next_path } })
    owned = next_path
  end
end

local function changed(pkg)
  if pkg.name == "clangd" then refresh() end
end

function M.setup()
  local config = require("config.settings")
  local server = config.get("lsp.servers.clangd", {})
  if server == false or server.cmd then return end
  local lsp = config.get("scoper.lsp", {})
  if
    lsp.cmd
    or lsp.mode == "native"
    or lsp.mode == "disabled"
    or (not lsp.mode and lsp.clangd == false)
  then
    return
  end
  for _, event in ipairs({ "package:install:success", "package:uninstall:success" }) do
    registry:off(event, changed)
    registry:on(event, changed)
  end
  refresh()
end

return M
