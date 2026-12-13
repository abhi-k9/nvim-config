-- Start with an empty Mason registry. The parent may already have registered
-- the network source, and a second mason.setup() appends rather than replaces.
if arg and arg[1] == "offline-registry" then
  local scenario = arg[2]
  for i = 3, #arg do
    vim.opt.rtp:prepend(arg[i])
  end
  vim.opt.rtp:prepend(vim.fn.getcwd())
  local root = vim.fn.tempname()
  vim.env.XDG_DATA_HOME = root .. "/data"
  vim.env.XDG_STATE_HOME = root .. "/state"
  vim.fn.mkdir(vim.fn.stdpath("log"), "p")

  -- Real local builds and receipts, including an unrelated tool we can
  -- safely uninstall. Replacing a module publishes a new registry revision.
  local index = {}
  package.loaded["test-registry"] = index
  local function publish(name, version)
    index[name] = "test-registry." .. name
    package.loaded[index[name]] = {
      schema = "registry+v1",
      name = name,
      description = "Local fixture",
      homepage = "https://example.org",
      licenses = {},
      languages = {},
      categories = {},
      source = { id = "pkg:generic/" .. name .. "@" .. version, build = { run = "echo installed" } },
    }
  end
  local tools = { "debugpy", "lua-language-server", "unrelated" }
  for _, name in ipairs(tools) do
    publish(name, "1.0.0")
  end
  publish("ruff", "1.0.0") -- declared server, deliberately absent on disk
  require("mason").setup({
    install_root_dir = root .. "/mason",
    registries = { "lua:test-registry" },
    registry_cache = { duration = -1 }, -- force refresh without a wall-clock sleep
  })
  local registry = require("mason-registry")
  local installer = require("mason-tool-installer")
  installer.setup({ ensure_installed = tools, run_on_start = false, sync_timeout = 10000 })
  assert(installer.check_install(false, true))
  assert(#registry.get_installed_package_names() == #tools)

  -- Resolve the real specs without enabling the LSP bridge. Synthetic builds
  -- need no network, unzip or Python.
  require("config.tooling").install_supported = function()
    return true
  end
  require("config.settings").configure({
    tools = { servers = { "lua_ls@1.0.0", "ruff" }, packages = { "debugpy" } },
  })
  local spec = require("plugins.formatting")[2]
  local opts = spec.opts
  require("config.tool_intent").resolved = function()
    return {
      servers = require("plugins.lsp")[2].opts.ensure_installed,
      packages = opts.ensure_installed,
    }
  end
  spec.config(spec, opts)
  assert(#opts.ensure_installed == 1, "mutated declared package list")
  assert(not package.loaded["mason-lspconfig"])

  if scenario == "cleanup" then
    assert(installer.check_install(false, true))
    assert(not registry.is_installed("ruff"), "tool installer took over server installation")
    local plan = installer.clean({ dry_run = true })
    assert(vim.deep_equal(plan, { "unrelated" }), vim.inspect(plan))
    assert(registry.is_installed("unrelated"))
    installer.clean()
    assert(vim.wait(5000, function()
      return not registry.is_installed("unrelated")
    end))
    assert(registry.is_installed("lua-language-server") and registry.is_installed("debugpy"))
  else
    local pkg = registry.get_package("debugpy")
    publish("debugpy", "2.0.0")
    assert(pkg:get_latest_version() == "1.0.0")
    assert(installer.check_install(true, true))
    assert(pkg:get_installed_version() == "2.0.0", "stale registry suppressed the update")
  end
  print("installer verified")
  return
end

describe("Mason tool installer", function()
  local function verify(scenario)
    local plugins = require("lazy.core.config").plugins
    local result = vim
      .system({
        vim.v.progpath,
        "--headless",
        "--noplugin",
        "-u",
        "NONE",
        "-i",
        "NONE",
        "-l",
        "tests/mason_installer_spec.lua",
        "offline-registry",
        scenario,
        plugins["mason.nvim"].dir,
        plugins["mason-tool-installer.nvim"].dir,
      }, { text = true })
      :wait(30000)
    local output = (result.stdout or "") .. (result.stderr or "")
    assert.equals(0, result.code, output)
    assert.matches("installer verified", output)
  end

  it("protects the server owner's packages in preview and cleanup", function()
    verify("cleanup")
  end)

  it("updates an unpinned tool when its cached version looks current", function()
    verify("update")
  end)
end)
