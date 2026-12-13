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
      plugins = function()
        return {}
      end,
    }
    assert.has_error(specs.missing)
  end)

  it("reads the current public list without caching stale installation flags", function()
    local plugin = { name = "example", _ = { installed = false } }
    package.loaded.lazy = {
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
