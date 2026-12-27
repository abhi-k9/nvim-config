-- Prepare real Mason receipts entirely from local build commands. Keep fixture
-- setup separate from the read-only phase, including the registry source.
local f = vim.fn
local root = f.tempname()
local win = f.has("win32") == 1
local lazy = f.stdpath("data") .. "/lazy"
vim.opt.rtp:prepend(f.getcwd())
vim.opt.rtp:prepend(lazy .. "/mason.nvim")
vim.opt.rtp:prepend(lazy .. "/mason-tool-installer.nvim")
vim.env.XDG_DATA_HOME = root .. "/data"
vim.env.XDG_STATE_HOME = root .. "/state"
f.mkdir(f.stdpath("log"), "p")
local index = {}
package.loaded["health-registry"] = index
local function register(name, command)
  index[name] = "health-registry." .. name
  package.loaded[index[name]] = {
    schema = "registry+v1",
    name = name,
    description = "Fixture",
    homepage = "https://example.org",
    licenses = {},
    languages = {},
    categories = {},
    source = {
      id = "pkg:generic/" .. name .. "@1.0.0",
      build = {
        run = win and [[Copy-Item "$env:SystemRoot\System32\where.exe" tool.exe]]
          or "printf '#!/bin/sh\\nexit 0\\n' > tool && chmod +x tool",
      },
    },
    bin = { [command or name] = win and "tool.exe" or "tool" },
  }
end
register("sample-server", "sample-language-server")
package.loaded[index["sample-server"]].neovim = { lspconfig = "samplels" }
for _, name in ipairs({ "old", "partial", "waiting", "blocked", "disabled", "external", "absent" }) do
  register(name)
end
local mason = root .. "/mason"
require("mason").setup({ install_root_dir = mason, registries = { "lua:health-registry" } })
local installer = require("mason-tool-installer")
installer.setup({
  ensure_installed = { "sample-server", "old", "partial" },
  run_on_start = false,
  sync_timeout = 15000,
})
assert(installer.check_install(false, true))
local registry = require("mason-registry")
local function forbid()
  error("unexpected installer operation")
end
registry.refresh, registry.update = forbid, forbid
for name in pairs(index) do
  local pkg = registry.get_package(name)
  pkg.install, pkg.uninstall = forbid, forbid
end
local active = registry.get_package("waiting"):new_install_handle()
local partial = registry.get_package("partial")
local launcher = assert(next(partial:get_receipt():or_else(nil):get_links().bin))
assert(f.delete(mason .. "/bin/" .. launcher) == 0)
local extra = root .. "/path"
f.mkdir(extra, "p")
local exe = extra .. "/external" .. (win and ".exe" or "")
assert(vim.uv.fs_copyfile(vim.v.progpath, exe))
if not win then assert(f.setfperm(exe, "rwx------") == 1) end
vim.env.PATH = extra .. (win and ";" or ":") .. mason .. "/bin"
local declared = {
  servers = { "samplels@1.0.0" },
  packages = {
    "absent",
    "partial",
    "old@2.0.0",
    "waiting",
    "external",
    { "disabled", condition = false },
    {
      "blocked",
      install_condition = function()
        return false
      end,
    },
  },
  parsers = {},
}
local intent = require("config.tool_intent")
local before =
  intent.missing_packages(intent.packages(declared.servers, declared.packages), registry)
assert(vim.tbl_contains(before, "missing mason external"))
assert(vim.tbl_contains(before, "missing mason old@2.0.0 (installed: 1.0.0)"))
assert(#before == 6, vim.inspect(before))
intent.resolved = function()
  return declared
end
local function report()
  vim.cmd("checkhealth config")
  local buf = vim.api.nvim_get_current_buf()
  assert(vim.wait(5000, function()
    return vim.bo[buf].filetype == "checkhealth"
  end))
  local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  assert(not text:find("Failed to run healthcheck", 1, true), text)
  assert(not package.loaded["mason-lspconfig"])
  return text
end
local text = report()
for _, message in ipairs({
  "sample-server@1.0.0 — installed (receipt and launchers checked)",
  "old@2.0.0 — incorrect version (installed: 1.0.0)",
  "partial — incomplete (missing launcher or target:",
  "external — missing. External executable on PATH:",
  "Intentionally disabled Mason package: disabled",
  "waiting — installing in this editor",
  "absent — missing. Install blocked",
  ":MasonInstall --force old@2.0.0",
  "offline seed requirements",
  "blocked — missing. Install blocked by install_condition",
}) do
  assert(text:find(message, 1, true), message .. "\n" .. text)
end
assert(not text:find("waiting — missing", 1, true))
assert(
  vim.deep_equal(
    before,
    intent.missing_packages(intent.packages(declared.servers, declared.packages), registry)
  )
)
-- Simulate a truncated link inventory with the real package still installed.
-- A successful health scan must not let seed preflight reuse the old receipt.
local sample = registry.get_package("sample-server")
local receipt = sample:get_receipt_path()
local data = vim.json.decode(f.readfile(receipt, "B"))
data.links.bin = nil
assert(f.writefile({ vim.json.encode(data) }, receipt) == 0)
local problem = "receipt has no launcher links"
assert(report():find("sample-server@1.0.0 — incomplete (" .. problem .. ")", 1, true))
local missing = intent.missing_packages(intent.packages(declared.servers, {}), registry)
assert(vim.deep_equal({ "missing mason sample-server@1.0.0 (" .. problem .. ")" }, missing))
active:close()
local metadata = 0
registry.get_all_package_specs = function()
  metadata = metadata + 1
  error("unreadable metadata")
end
declared = { servers = {}, packages = { "waiting", "external" }, parsers = {} }
text = report()
assert(metadata == 0 and text:find("waiting — missing", 1, true), text)
declared = { servers = { "unknownls", "lua_ls" }, packages = {}, parsers = {} }
text = report()
assert(metadata == 1 and text:find("unknownls — unknown server alias", 1, true), text)
assert(
  text:find("lua-language-server — missing", 1, true) and text:find(":MasonUpdate", 1, true),
  text
)
declared = { servers = {}, packages = {}, parsers = {} }
assert(report():find("No Mason requirements selected", 1, true))
assert(metadata == 1)
f.delete(root, "rf")
io.stdout:write("verified disposable Mason health profiles\n")
