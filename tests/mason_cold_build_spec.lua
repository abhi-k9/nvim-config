-- The host test init can load Mason through another plugin. Start a child
-- with the installed plugins so command registration is genuinely cold.
if arg and arg[1] == "cold-build" then
  local lazy_dir, mason_dir = arg[2], arg[3]
  vim.opt.rtp:prepend(vim.fn.getcwd())
  vim.opt.rtp:prepend(lazy_dir)
  vim.opt.rtp:prepend(mason_dir)

  local registry = require("mason-registry")
  local updates = 0
  registry.update = function(callback)
    updates = updates + 1
    callback(true, {})
  end
  local spec = dofile("tests/fixtures/mason_specs.lua").mason
  spec.dir = mason_dir
  vim.go.loadplugins = true
  require("lazy").setup({ spec }, {
    install = { missing = false },
    change_detection = { enabled = false },
    performance = { rtp = { reset = false } },
  })
  local plugin = require("lazy.core.config").plugins["mason.nvim"]
  local eligible = false
  require("config.tooling").mason_download_ready = function()
    return eligible
  end
  plugin.build(plugin)
  assert(not plugin._.loaded and vim.fn.exists(":MasonUpdate") == 0)
  assert(updates == 0, "ineligible build requested a registry update")

  eligible = true
  plugin.build(plugin)
  assert(require("mason").has_setup and vim.fn.exists(":Mason") == 2)
  assert(updates == 1, "eligible build must update exactly once")
  io.stdout:write("cold build verified\n")
  return
end

describe("Mason cold build", function()
  it("loads Mason and updates its registry only for an eligible build", function()
    local plugins = require("lazy.core.config").plugins
    local result = vim
      .system({
        vim.v.progpath,
        "--headless",
        "--noplugin",
        "-u",
        "NONE",
        "-l",
        "tests/mason_cold_build_spec.lua",
        "cold-build",
        plugins["lazy.nvim"].dir,
        plugins["mason.nvim"].dir,
      }, { text = true })
      :wait(10000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, result.stderr)
    assert.matches("cold build verified", result.stdout)
  end)
end)
