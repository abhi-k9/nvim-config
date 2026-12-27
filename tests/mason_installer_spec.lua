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
  local function install(seed)
    require("mason").setup({
      install_root_dir = root .. "/mason",
      registries = { "lua:test-registry" },
      registry_cache = { duration = -1 }, -- force refresh without a wall-clock sleep
    })
    local registry = require("mason-registry")
    local installer = require("mason-tool-installer")
    installer.setup({ ensure_installed = seed, run_on_start = false, sync_timeout = 20000 })
    assert(installer.check_install(false, true))
    assert(#registry.get_installed_package_names() == #seed)
    return registry, installer
  end

  if scenario == "preflight" or scenario == "broken-registry" then
    publish("lua-language-server", "3.13.5")
    publish("dockerfile-language-server", "1.0.0")
    package.loaded[index["dockerfile-language-server"]].neovim = { lspconfig = "dockerls" }
    local registry = install({ "lua-language-server" })
    registry.refresh = function()
      error("preflight refreshed the registry")
    end
    if scenario == "broken-registry" then
      registry.get_all_package_specs = function()
        error("unreadable local metadata")
      end
    end
    -- Stand in for the declared profile only. Read aliases and the pinned
    -- receipt from real Mason, with no LSP bridge on the runtime path.
    local specs = require("config.plugin_spec")
    specs.missing = function()
      return {}
    end
    specs.options = function(name)
      if name == "mason-lspconfig.nvim" then
        return { ensure_installed = { "lua_ls@3.13.5", "rust_analyzer", "dockerls" } }
      end
      if name == "mason-tool-installer.nvim" then
        return { ensure_installed = { { "debugpy", condition = false } } }
      end
      return {}
    end
    vim.env.OFFLINE_SEED_CHECK_OUT = nil
    dofile("scripts/offline-seed-check.lua")
    return
  end

  if scenario ~= "cleanup" and scenario ~= "update" then
    local intent = require("config.tool_intent")
    local specs = dofile("tests/fixtures/mason_specs.lua")
    local spec = specs.tools
    local servers = specs.servers.opts.ensure_installed
    local packages = spec.opts.ensure_installed
    local all = vim.tbl_keys(intent.packages(servers, packages))
    assert(#servers == 13 and #all == 22)
    local seed = {}
    for _, name in ipairs(all) do
      publish(name, "1.0.0")
      if scenario ~= "missing" or name ~= "debugpy" and name ~= "clang-format" then
        table.insert(seed, name)
      end
    end
    publish("unrelated", "1.0.0")
    local registry, installer = install(seed)
    if scenario == "pins" then packages = { "debugpy@1.0.0" } end
    if scenario == "limited" then packages = { "debugpy", "stylua" } end
    require("config.plugin_spec").options = function(plugin)
      assert(plugin == "mason-lspconfig.nvim")
      return { ensure_installed = servers }
    end
    local probes, system, executable = 0, vim.system, vim.fn.executable
    local node_probes = 0
    if scenario == "node" then
      local exepath = vim.fn.exepath
      vim.fn.exepath = function(bin)
        return bin == "node" and vim.v.progpath or exepath(bin)
      end
    end
    -- Keep builds real. Control only prerequisite availability in CI.
    if scenario ~= "bench" then
      vim.fn.executable = function(bin)
        if scenario == "node" and (bin == "node" or bin == "npm") then return 1 end
        if scenario == "limited" and (bin == "python3" or bin == "python") then return 0 end
        if bin == "curl" or bin == "python3" or bin == "unzip" then return 1 end
        return executable(bin)
      end
    end
    vim.system = function(cmd, ...)
      if
        cmd[2] == "--version"
        and (cmd[1] == vim.v.progpath or vim.fs.basename(cmd[1]):match("^node"))
      then
        node_probes = node_probes + 1
        return {
          wait = function()
            return { code = 0, signal = 0, stdout = "v20.20.2" }
          end,
        }
      end
      if cmd[3] and cmd[3]:find("ensurepip", 1, true) then
        probes = probes + 1
        if scenario ~= "bench" then
          return {
            wait = function()
              return { code = 0, signal = 0 }
            end,
          }
        end
      end
      return system(cmd, ...)
    end
    local t0 = vim.uv.hrtime()
    spec.opts.ensure_installed = packages
    -- Loading the command plugin also schedules its startup check. This fixture
    -- drives both checks explicitly and counts exactly their completion events.
    if scenario == "node" then spec.opts.run_on_start = false end
    spec.config(nil, spec.opts)
    local t1 = vim.uv.hrtime()
    assert(installer.check_install(nil, true))
    local t2 = vim.uv.hrtime()
    assert(installer.check_install(true, true))
    local t3 = vim.uv.hrtime()
    assert(node_probes == 0, "current packages must not probe Node")
    if scenario == "node" then
      -- A cached generic source becomes a known npm release only on refresh.
      -- Never allow a regression here to start a real network install.
      local done = 0
      vim.api.nvim_create_autocmd("User", {
        pattern = "MasonToolsStartingInstall",
        callback = function()
          error("unexpected install")
        end,
      })
      vim.api.nvim_create_autocmd("User", {
        pattern = "MasonToolsUpdateCompleted",
        callback = function(ev)
          assert(#ev.data == 0)
          done = done + 1
        end,
      })
      publish("prettierd", "0.29.0")
      package.loaded[index.prettierd].source = { id = "pkg:npm/%40fsouza/prettierd@0.29.0" }
      assert(installer.check_install(nil, true))
      assert(node_probes == 0 and done == 1)
      vim.cmd.runtime("plugin/mason-tool-installer.lua")
      vim.cmd.MasonToolsUpdateSync()
      assert(node_probes == 1 and done == 2)
      assert(registry.get_package("prettierd"):get_installed_version() == "1.0.0")
      assert(vim.deep_equal({}, installer.clean({ dry_run = true })))
      print("installer verified")
      return
    end
    if scenario == "limited" then
      publish("debugpy", "2.0.0")
      publish("stylua", "2.0.0")
      assert(installer.check_install(true, true))
      assert(registry.get_package("debugpy"):get_installed_version() == "1.0.0")
      assert(registry.get_package("stylua"):get_installed_version() == "2.0.0")
      assert(probes == 0)
      print("installer verified")
      return
    end
    if scenario == "bench" then
      print(vim.json.encode({
        setup = (t1 - t0) / 1e6,
        first = (t2 - t1) / 1e6,
        update = (t3 - t2) / 1e6,
        probes = probes,
      }))
      return
    end
    assert(probes == (scenario == "missing" and 1 or 0), "unexpected Python probes: " .. probes)
    assert(#registry.get_installed_package_names() == 22)
    if scenario == "pins" then
      spec.opts.ensure_installed = { "debugpy@2.0.0" }
      spec.config(nil, spec.opts)
      assert(installer.check_install(false, true))
      assert(probes == 1 and registry.get_package("debugpy"):get_installed_version() == "2.0.0")
    else
      assert(vim.deep_equal({}, installer.clean({ dry_run = true })))
      installer.register({ "unrelated" })
      assert(installer.check_install(false, true))
      spec.config(nil, spec.opts)
      assert(vim.deep_equal({ "unrelated" }, installer.clean({ dry_run = true })))
      installer.clean()
      assert(vim.wait(5000, function()
        return not registry.is_installed("unrelated")
      end))
      for _, name in ipairs(all) do
        assert(registry.is_installed(name), name)
      end
    end
    print("installer verified")
    return
  end
  local tools = { "debugpy", "lua-language-server", "unrelated" }
  for _, name in ipairs(tools) do
    publish(name, "1.0.0")
  end
  publish("ruff", "1.0.0") -- declared server, deliberately absent on disk
  local registry, installer = install(tools)

  -- Resolve the real specs without enabling the LSP bridge. Synthetic builds
  -- need no network, unzip or Python.
  require("config.tooling").install_supported = function()
    return true
  end
  require("config.settings").configure({
    tools = { servers = { "lua_ls@1.0.0", "ruff" }, packages = { "debugpy" } },
  })
  local specs = dofile("tests/fixtures/mason_specs.lua")
  local spec = specs.tools
  local opts = spec.opts
  require("config.plugin_spec").options = function(plugin)
    assert(plugin == "mason-lspconfig.nvim")
    return specs.servers.opts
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
    if scenario == "broken-registry" then
      assert.equals(1, result.code, output)
      return vim.json.decode(result.stdout)
    end
    assert.equals(0, result.signal, output)
    assert.equals(0, result.code, output)
    if scenario == "preflight" then return vim.json.decode(result.stdout) end
    assert.matches("installer verified", output)
  end

  it(
    "checks strict offline requirements and custom aliases without starting the LSP bridge",
    function()
      assert.same({
        version = 1,
        missing = { "missing mason dockerfile-language-server", "missing mason rust-analyzer" },
      }, verify("preflight"))
    end
  )

  it("refuses to certify an offline seed when local metadata cannot be read", function()
    assert.matches("unreadable local metadata", verify("broken-registry").error)
  end)

  it("skips Python for 22 current tools and protects all 13 servers", function()
    verify("current")
  end)

  it("checks Node after refresh only for a pending update and completes a veto", function()
    verify("node")
  end)

  it("shares one Python probe across two pending installations", function()
    verify("missing")
  end)

  it("updates unrelated packages while Python is unavailable", function()
    verify("limited")
  end)

  it("checks Python only when an exact pin needs installation", function()
    verify("pins")
  end)

  it("protects the server owner's packages in preview and cleanup", function()
    verify("cleanup")
  end)

  it("updates an unpinned tool when its cached version looks current", function()
    verify("update")
  end)
end)
