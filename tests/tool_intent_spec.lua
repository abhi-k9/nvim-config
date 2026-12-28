local settings = require("config.settings")
local intent = require("config.tool_intent")

describe("declared tool intent", function()
  before_each(function()
    settings.reset()
  end)
  after_each(function()
    settings.reset()
  end)

  it(
    "normalizes server pins and distinguishes explicit disablement from unavailable requirements",
    function()
      settings.configure({ lsp = { servers = { clangd = false } } })
      local wanted = intent.packages({ "lua_ls@3.13.5", "clangd" }, {
        { "debugpy", condition = false },
        "stylua",
        {
          "ruff",
          version = "0.15.0",
          condition = function()
            return true
          end,
        },
      })
      assert.equals("3.13.5", wanted["lua-language-server"].version)
      assert.is_false(wanted.debugpy.enabled)
      assert.is_false(wanted.clangd.enabled)
      assert.is_true(wanted.stylua.enabled)
      local missing = intent.missing_packages(wanted, {
        is_installed = function()
          return false
        end,
      })
      assert.same(
        { "missing mason lua-language-server", "missing mason ruff", "missing mason stylua" },
        missing
      )
    end
  )

  it("rejects invalid pins at the declaration even for disabled packages", function()
    assert.has_error(function()
      intent.packages({ "lua_ls@" }, {})
    end, "version pins must use name@version")
    for _, version in ipairs({ "", false, 42 }) do
      assert.has_error(function()
        intent.packages({}, { { "stylua", version = version, condition = false } })
      end, "tool version must be a nonempty string")
    end
  end)

  it(
    "rejects a missing condition result instead of silently omitting a seed requirement",
    function()
      assert.has_error(function()
        intent.packages({}, { { "stylua", condition = function() end } })
      end, "tool condition must return a boolean")
    end
  )

  it("rejects conflicting ranges and a combined exact pin and range", function()
    local range = { "prettierd", version_range = "^0.28" }
    for _, entries in ipairs({ { range, "prettierd" }, { "prettierd", range } }) do
      assert.equals("^0.28", intent.packages({}, entries).prettierd.range)
    end
    assert.has_error(function()
      intent.packages({}, { range, { "prettierd", version_range = "^0.29" } })
    end, "conflicting version requirements for Mason package prettierd")
    assert.has_error(function()
      intent.packages({}, { { "prettierd@0.28.1", version_range = "^0.28" } })
    end, "cannot specify both version and version_range for prettierd")
  end)

  it("compares wildcard ranges using the pinned installer's spelling", function()
    local wanted = intent.packages({}, {
      { "prettierd", version_range = "0.28.X" },
      { "prettierd", version_range = "0.28.x" },
    })
    assert.equals("0.28.x", wanted.prettierd.range)
    assert.equals(
      "*",
      intent.packages({}, { { "prettierd", version_range = "X" } }).prettierd.range
    )
  end)

  it("reads one fresh server policy per package resolution", function()
    local root = vim.fn.getcwd(-1, -1)
    settings.configure({ lsp = { servers = { clangd = false } } })
    settings.for_project(root, { lsp = { servers = { lua_ls = false } } })
    local get, reads = settings.get, 0
    settings.get = function(path, ...)
      if path:match("^lsp%.servers") then reads = reads + 1 end
      return get(path, ...)
    end
    local ok, err = pcall(function()
      local servers = { "clangd", "lua_ls@3", "pyright" }
      local wanted = intent.packages(servers, {}, {})
      assert.is_false(wanted.clangd.enabled)
      assert.is_false(wanted.lua_ls.enabled)
      assert.is_true(wanted.pyright.enabled)
      assert.equals(1, reads)
      settings.for_project(root, { lsp = { servers = { lua_ls = {} } } })
      assert.is_true(intent.packages(servers, {}, {}).lua_ls.enabled)
      assert.equals(2, reads)
      intent.packages({}, { "stylua" }, {})
      assert.equals(2, reads)
    end)
    settings.get = get
    assert.is_true(ok, tostring(err))
  end)

  it("checks actual installed versions and refuses incompatible pins", function()
    local wanted = intent.packages({ "lua_ls@3.13.5" }, {})
    local version = "3.13.4"
    local receipt = {
      get_links = function()
        return {}
      end,
      get_installed_package_version = function()
        return version
      end,
    }
    local registry = {
      is_installed = function()
        return true
      end,
      get_package = function()
        return {
          get_receipt = function()
            return {
              or_else = function()
                return receipt
              end,
            }
          end,
        }
      end,
    }
    assert.same(
      { "missing mason lua-language-server@3.13.5 (installed: 3.13.4)" },
      intent.missing_packages(wanted, registry)
    )
    assert.has_error(function()
      intent.packages({ "lua_ls@3.13.5" }, { "lua-language-server@3.14.0" })
    end)
    version = "3.13.5"
    assert.same({}, intent.missing_packages(wanted, registry))
  end)

  it("reports an unpinned package with a missing receipt or broken launcher", function()
    local settings_module = require("mason.settings")
    local previous, dir = settings_module.current.install_root_dir, vim.fn.tempname()
    settings_module.current.install_root_dir = dir
    vim.fn.mkdir(dir .. "/bin", "p")
    local pkg = require("mason-core.package"):new({
      schema = "registry+v1",
      description = "",
      homepage = "",
      licenses = {},
      categories = {},
      languages = {},
      name = "prettierd",
      source = { id = "pkg:npm/%40fsouza/prettierd@0.29.0" },
    }, {})
    local registry = {
      is_installed = function()
        return pkg:is_installed()
      end,
      get_package = function()
        return pkg
      end,
    }
    local result, err = pcall(function()
      local wanted = intent.packages({}, { "prettierd" })
      local path = pkg:get_install_path()
      vim.fn.mkdir(path, "p")
      assert.same(
        { "missing mason prettierd (missing install receipt)" },
        intent.missing_packages(wanted, registry)
      )
      local launcher = vim.fn.has("win32") == 1 and "prettierd.cmd" or "prettierd"
      local data = { schema_version = "2.0", links = { bin = { [launcher] = "entry" } } }
      vim.fn.writefile({ vim.json.encode(data) }, pkg:get_receipt_path())
      vim.fn.writefile({ "launcher" }, dir .. "/bin/" .. launcher)
      assert.same(
        { "missing mason prettierd (missing launcher or target: " .. launcher .. ")" },
        intent.missing_packages(wanted, registry)
      )
      vim.fn.writefile({ "target" }, path .. "/entry")
      if vim.fn.has("win32") == 0 then
        assert.equals(1, vim.fn.setfperm(dir .. "/bin/prettierd", "rw-------"))
        assert.same(
          { "missing mason prettierd (launcher is not executable: prettierd)" },
          intent.missing_packages(wanted, registry)
        )
        assert.equals(1, vim.fn.setfperm(dir .. "/bin/prettierd", "rwx------"))
      end
      assert.same({}, intent.missing_packages(wanted, registry))
    end)
    settings_module.current.install_root_dir = previous
    vim.fn.delete(dir, "rf")
    assert(result, err)
  end)

  it("preserves empty selections and per-filetype formatter replacement", function()
    settings.configure({
      tools = { servers = {}, parsers = {}, packages = {}, formatters = { lua = {} } },
    })
    assert.same({}, intent.option("servers", { "lua_ls" }))
    assert.same({}, intent.option("parsers", { "lua" }))
    assert.same({}, intent.option("packages", { "stylua" }))
    assert.same(
      { lua = {}, c = { "clang_format" } },
      require("config.tooling").formatters({ lua = { "stylua" }, c = { "clang_format" } })
    )
  end)

  it("keeps Python features when only one provider is selected", function()
    settings.configure({ tools = { servers = { "ruff" } } })
    assert.same(
      { ruff_hover = true, organize_imports = "ruff", type_checking = "basic" },
      intent.python_policy()
    )
    settings.configure({ tools = { servers = { "pyright" } } })
    assert.same(
      { ruff_hover = false, organize_imports = "pyright", type_checking = "basic" },
      intent.python_policy()
    )
    settings.configure({
      tools = { servers = { "pyright", "ruff" } },
      lsp = { python = { ruff_hover = true, organize_imports = "none", type_checking = "strict" } },
    })
    assert.same(
      { ruff_hover = true, organize_imports = "none", type_checking = "strict" },
      intent.python_policy()
    )
    assert.same({ "ruff_format" }, require("config.tooling").python_formatters())
  end)

  it("omits deliberately disabled parser provisioning from offline requirements", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local fixture, output = dir .. "/check.lua", dir .. "/report.json"
    local function check(automatic)
      vim.fn.writefile({
        "vim.opt.rtp:prepend(" .. string.format("%q", vim.fn.getcwd()) .. ")",
        "vim.g.treesitter_auto_install = " .. tostring(automatic),
        "package.loaded.lazy = { plugins = function() return {{name='nvim-treesitter', _={installed=true}, opts={parsers={'python'}}}} end }",
        "package.loaded.lazy.plugin_opts = function(p) return p.opts end",
        "package.loaded.lazy.plugin_state = function() return { installed = true } end",
        "package.loaded['nvim-treesitter.config'] = { get_installed = function() return {} end }",
        -- No compiler/download tools: this must not erase enabled intent.
        "vim.fn.executable = function() return 0 end",
        "vim.env.OFFLINE_SEED_CHECK_OUT = " .. string.format("%q", output),
        "dofile("
          .. string.format("%q", vim.fn.getcwd() .. "/scripts/offline-seed-check.lua")
          .. ")",
      }, fixture)
      local result = vim
        .system(
          { vim.v.progpath, "--headless", "--noplugin", "-u", "NONE", "-l", fixture },
          { text = true }
        )
        :wait(10000)
      assert.equals(0, result.signal, result.stderr)
      assert.equals(0, result.code, result.stderr)
      return vim.json.decode(table.concat(vim.fn.readfile(output), "\n"))
    end
    local ok, err = pcall(function()
      assert.same({ version = 1, missing = {} }, check(false))
      assert.same({ version = 1, missing = { "missing parser python" } }, check(true))
    end)
    vim.fn.delete(dir, "rf")
    assert.is_true(ok, tostring(err))
  end)
end)

describe("Mason server aliases", function()
  local saved, preloads
  local modules = { "mason-lspconfig", "mason-registry" }

  before_each(function()
    saved, preloads = {}, {}
    for _, name in ipairs(modules) do
      saved[name], preloads[name] = package.loaded[name], package.preload[name]
      package.loaded[name] = nil
    end
  end)

  after_each(function()
    for _, name in ipairs(modules) do
      package.loaded[name], package.preload[name] = saved[name], preloads[name]
    end
  end)

  it("uses loaded registry metadata for custom aliases and retains shipped fallbacks", function()
    package.loaded["mason-registry"] = {
      get_all_package_specs = function()
        return {
          { name = "dockerfile-language-server", neovim = { lspconfig = "dockerls" } },
          { name = "package-without-server" },
          { name = "invalid", neovim = { lspconfig = {} } },
        }
      end,
    }
    local mapping = intent.mapping()
    assert.equals("dockerfile-language-server", mapping.dockerls)
    assert.equals("lua-language-server", mapping.lua_ls)
    local wanted = intent.packages({ "dockerls@0.14.1" }, {})
    assert.equals("0.14.1", wanted["dockerfile-language-server"].version)
    assert.is_nil(wanted.dockerls)
    assert.is_nil(intent.server_packages.dockerls)
  end)

  it("uses loaded bridge aliases and reflects metadata updates", function()
    local name = "dockerfile-language-server"
    package.loaded["mason-lspconfig"] = {
      get_mappings = function()
        return { lspconfig_to_package = { dockerls = name } }
      end,
    }
    assert.equals(name, intent.mapping().dockerls)
    name = "custom-docker-server"
    assert.equals(name, intent.mapping().dockerls)
  end)

  it("does not autoload either metadata owner when absent", function()
    local loads = 0
    for _, name in ipairs(modules) do
      package.preload[name] = function()
        loads = loads + 1
        error("metadata owner must stay unloaded")
      end
    end
    assert.same(intent.server_packages, intent.mapping())
    assert.equals(0, loads)
    for _, name in ipairs(modules) do
      assert.is_nil(package.loaded[name])
    end
  end)

  it("validates package-only profiles without consulting either server metadata owner", function()
    local probes = 0
    local function probe()
      probes = probes + 1
      return {}
    end
    package.loaded["mason-registry"] = { get_all_package_specs = probe }
    package.loaded["mason-lspconfig"] = { get_mappings = probe }
    local wanted = intent.packages({}, { "stylua@2" })
    assert.equals("2", wanted.stylua.version)
    assert.equals(0, probes)
  end)

  it("retains shipped aliases when loaded metadata cannot be read", function()
    package.loaded["mason-registry"] = {
      get_all_package_specs = function()
        error("registry is unavailable")
      end,
    }
    package.loaded["mason-lspconfig"] = {
      get_mappings = function()
        error("mapping is unavailable")
      end,
    }
    assert.same(intent.server_packages, intent.mapping())
  end)
end)

describe("installer requirement validation", function()
  local config, plugin, previous_plugins, previous_lsp, previous_installer, previous_registry, calls

  before_each(function()
    settings.reset()
    config, plugin = require("lazy.core.config"), require("lazy.core.plugin")
    previous_plugins = config.plugins
    previous_lsp = package.loaded["mason-lspconfig"]
    previous_installer = package.loaded["mason-tool-installer"]
    previous_registry = package.loaded["mason-registry"]
    calls = { servers = 0, packages = 0 }
    package.loaded["mason-lspconfig"] = {
      setup = function()
        calls.servers = calls.servers + 1
      end,
    }
    package.loaded["mason-tool-installer"] = {
      setup = function()
        calls.packages = calls.packages + 1
      end,
    }
  end)

  after_each(function()
    config.plugins = previous_plugins
    package.loaded["mason-lspconfig"] = previous_lsp
    package.loaded["mason-tool-installer"] = previous_installer
    package.loaded["mason-registry"] = previous_registry
    settings.reset()
  end)

  local function configure(servers, packages, native)
    settings.configure({
      tools = { servers = native and {} or servers, packages = native and {} or packages },
    })
    local mason = dofile("tests/fixtures/mason_specs.lua")
    local specs = { mason.servers, mason.tools }
    if native then
      specs[#specs + 1] = {
        "mason-org/mason-lspconfig.nvim",
        opts = function(_, opts)
          opts.ensure_installed = servers
        end,
      }
      specs[#specs + 1] = {
        "abhi-k9/mason-tool-installer.nvim",
        opts = function(_, opts)
          return vim.tbl_extend("force", opts, { ensure_installed = packages })
        end,
      }
    end
    -- Exercise Lazy's actual opts inheritance/cache and the shipped config
    -- callbacks; direct intent.packages calls cannot catch missing wiring.
    config.plugins = plugin.Spec.new(specs, { pkg = false }).plugins
  end

  local function run(name)
    local spec = config.plugins[name]
    spec.config(spec, plugin.values(spec, "opts", false))
  end

  local owners = { "mason-lspconfig.nvim", "mason-tool-installer.nvim" }
  it("reads registry aliases once per bridge setup and checks fresh aliases on the next", function()
    local reads, package_name = 0, "custom-server"
    package.loaded["mason-registry"] = {
      get_all_package_specs = function()
        reads = reads + 1
        return { { name = package_name, neovim = { lspconfig = "custom" } } }
      end,
    }
    configure({ "custom@1" }, { "another-server@2" }, true)
    run(owners[1])
    assert.equals(1, reads)
    package_name = "another-server"
    local ok, err = pcall(run, owners[1])
    assert.is_false(ok)
    assert.is_truthy(
      tostring(err):find(
        "conflicting version requirements for Mason package another-server",
        1,
        true
      )
    )
    assert.equals(2, reads)
    assert.equals(1, calls.servers)
  end)

  it(
    "rejects custom server/package pins using loaded registry metadata before either setup",
    function()
      package.loaded["mason-registry"] = {
        get_all_package_specs = function()
          return { { name = "dockerfile-language-server", neovim = { lspconfig = "dockerls" } } }
        end,
      }
      configure({ "dockerls@0.14.1" }, { "dockerfile-language-server@0.14.0" }, true)
      for _, owner in ipairs(owners) do
        local ok, err = pcall(run, owner)
        assert.is_false(ok)
        assert.is_truthy(
          tostring(err):find(
            "conflicting version requirements for Mason package dockerfile-language-server",
            1,
            true
          )
        )
        assert.same({ servers = 0, packages = 0 }, calls)
      end
    end
  )

  for _, native in ipairs({ false, true }) do
    local source = native and "native Lazy opts" or "tool settings"
    it(
      "rejects duplicate package pins from " .. source .. " before either installer setup",
      function()
        configure({}, { "stylua@2.3.0", { "stylua", version = "2.3.1" } }, native)
        for _, owner in ipairs(owners) do
          local ok, err = pcall(run, owner)
          assert.is_false(ok)
          assert.is_truthy(
            tostring(err):find("conflicting version requirements for Mason package stylua", 1, true)
          )
          assert.same({ servers = 0, packages = 0 }, calls)
        end
      end
    )

    it(
      "rejects server/package pin conflicts from " .. source .. " before either installer setup",
      function()
        configure({ "lua_ls@3.13.5" }, { "lua-language-server@3.14.0" }, native)
        for _, owner in ipairs(owners) do
          local ok, err = pcall(run, owner)
          assert.is_false(ok)
          assert.is_truthy(
            tostring(err):find(
              "conflicting version requirements for Mason package lua-language-server",
              1,
              true
            )
          )
          assert.same({ servers = 0, packages = 0 }, calls)
        end
      end
    )
  end

  it(
    "excludes boolean and function false conditions from conflicts before both installer setups",
    function()
      configure({ "lua_ls@3.13.5" }, {
        { "lua-language-server", version = "3.14.0", condition = false },
        {
          "stylua",
          version = "2.3.0",
          condition = function()
            return false
          end,
        },
        "stylua@2.3.1",
      }, true)
      for _, owner in ipairs(owners) do
        run(owner)
      end
      assert.same({ servers = 1, packages = 1 }, calls)
    end
  )
end)
