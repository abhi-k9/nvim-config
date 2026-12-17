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

-- Scoper reads cmd_env.PATH when constructing each managed command.
-- Provide a lookup, not a value copied into the child process environment:
-- another editor can replace the package without emitting a local event.
-- Normal table iteration still forwards only the user's environment keys.
local function lookup(_, key)
  if key ~= "PATH" then return end
  local ok, updated = pcall(server_path, vim.env.PATH or "")
  -- Nil falls through to Scoper's ordinary trusted PATH search.
  if ok then return updated end
end

function M.setup()
  local config = require("config.settings")
  local server = config.get("lsp.servers.clangd", {})
  if server == false then return end
  local lsp = config.get("scoper.lsp", {})
  if lsp.mode == "native" or lsp.mode == "disabled" or (not lsp.mode and lsp.clangd == false) then
    return
  end
  -- Bare argv with extra flags still uses Scoper's managed lookup.
  local cmd = lsp.cmd or server.cmd
  if type(cmd) == "table" then cmd = cmd[1] end
  if cmd and cmd ~= "clangd" then return end
  local env = (vim.lsp.config.clangd or {}).cmd_env or {}
  if getmetatable(env) then return end
  for key in pairs(env) do
    if key:lower() == "path" then return end
  end
  -- Merge a fresh per-server environment after user settings. Do not
  -- decorate an inherited table that could be shared with another server.
  vim.lsp.config("clangd", { cmd_env = {} })
  setmetatable(vim.lsp.config.clangd.cmd_env, { __index = lookup })
end

return M
