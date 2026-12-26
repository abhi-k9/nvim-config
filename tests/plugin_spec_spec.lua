describe("plugin metadata", function()
  local specs = require("config.plugin_spec")
  local lazy

  before_each(function()
    lazy = package.loaded.lazy
  end)

  after_each(function()
    package.loaded.lazy = lazy
  end)

  it("keeps optional probes passive and refuses to certify an unknown installation", function()
    package.loaded.lazy = nil
    assert.is_nil(specs.find("snacks.nvim"))
    assert.same({}, specs.options("absent"))
    assert.is_nil(package.loaded.lazy)
    assert.has_error(specs.missing)
    package.loaded.lazy = {
      plugin_state = lazy.plugin_state,
      plugin_opts = lazy.plugin_opts,
      plugins = function()
        return {}
      end,
    }
    assert.has_error(specs.missing)
  end)

  it("does not mistake a command fallback for an inspection API", function()
    package.loaded.lazy = setmetatable({}, {
      __index = function(_, key)
        error("unexpected Lazy command: " .. key)
      end,
    })
    assert.is_nil(specs.list())
    assert.same({}, specs.options("missing"))
    assert.is_false(specs.is_loaded("missing"))
    assert.has_error(specs.missing)
  end)

  it("reads the current public list without caching stale installation flags", function()
    local plugin = { name = "example", _ = { installed = false } }
    package.loaded.lazy = {
      plugin_state = lazy.plugin_state,
      plugin_opts = lazy.plugin_opts,
      plugins = function()
        return { plugin }
      end,
    }
    assert.equals(plugin, specs.find("example"))
    assert.same({ "example" }, specs.missing())
    plugin._.installed = true
    assert.same({}, specs.missing())
    plugin = { name = "replacement", _ = { installed = true } }
    assert.is_nil(specs.find("example"))
  end)

  local function inventory(parsers)
    local plugin = require("lazy.core.plugin").Spec.new({
      { "example/mason-lspconfig.nvim", opts = { ensure_installed = { "ruff" } } },
      { "example/mason-tool-installer.nvim", opts = { ensure_installed = { "stylua" } } },
      { "example/nvim-treesitter", opts = parsers },
    }, { pkg = false })
    local reads = 0
    package.loaded.lazy = {
      plugin_state = lazy.plugin_state,
      plugin_opts = lazy.plugin_opts,
      plugins = function()
        reads = reads + 1
        return vim.tbl_values(plugin.plugins)
      end,
    }
    return function()
      return reads
    end
  end

  it("validates both Mason owners without evaluating unrelated parser options", function()
    local reads = inventory(function()
      error("parser prerequisites unavailable")
    end)
    local intent = require("config.tool_intent")
    local tools = intent.validate_installation("packages", { ensure_installed = { "debugpy" } })
    assert.is_truthy(tools.debugpy)
    assert.is_truthy(tools.ruff)
    assert.is_nil(tools.stylua)
    local servers = intent.validate_installation("servers", { ensure_installed = { "pyright" } })
    assert.is_truthy(servers.pyright)
    assert.is_truthy(servers.stylua)
    assert.is_nil(servers.ruff)
    assert.equals(2, reads())
  end)

  it("uses one current plugin list for each health inventory or Python policy", function()
    local reads = inventory({ parsers = { "lua" } })
    local intent = require("config.tool_intent")
    assert.same(
      { packages = { "stylua" }, servers = { "ruff" }, parsers = { "lua" } },
      intent.resolved()
    )
    assert.equals(1, reads())
    assert.is_true(intent.python_policy().ruff_hover)
    assert.equals(2, reads())
  end)

  it("uses Lazy's merged build options before the plugin loads", function()
    local resolved = require("lazy.core.plugin").Spec.new({
      { "example/fixture", opts = { keep = true } },
      {
        "example/fixture",
        opts = function(_, opts)
          opts.parsers = { "lua" }
        end,
      },
    }, { pkg = false }).plugins.fixture
    assert.same({ keep = true, parsers = { "lua" } }, specs.options(resolved))
    assert.is_nil(package.loaded.fixture)
  end)
end)
