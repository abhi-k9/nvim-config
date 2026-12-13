describe("Bufferline fork options", function()
  local line, diagnostics, settings, plugin, original_get, buffer, namespace, original_config
  before_each(function()
    line = require("bufferline")
    diagnostics = require("bufferline.diagnostics")
    settings = require("config.settings")
    settings.reset()
    for _, spec in ipairs(dofile("lua/plugins/ui.lua")) do
      if spec[1] == "abhi-k9/bufferline.nvim" then plugin = spec end
    end
    original_get = diagnostics.get
    original_config = vim.diagnostic.config()
    vim.diagnostic.config({ virtual_text = false, signs = false, underline = false })
    buffer = vim.api.nvim_create_buf(true, false)
    namespace = vim.api.nvim_create_namespace("fork-config-cache")
  end)
  after_each(function()
    settings.reset()
    vim.diagnostic.reset(namespace)
    vim.api.nvim_buf_delete(buffer, { force = true })
    vim.diagnostic.config(original_config)
    line.setup({})
  end)

  it("labels only the first nine jump targets after grouping", function()
    local label = plugin.opts().options.numbers
    assert.equals(
      "¹",
      label({
        ordinal = 10,
        jump_position = 1,
        raise = function(n)
          assert.equals(1, n)
          return "¹"
        end,
      })
    )
    assert.equals("", label({ ordinal = 1, jump_position = 10 }))
  end)

  it("retains the selected label and shows all four severity counts", function()
    local opts = plugin.opts().options
    assert.is_false(opts.diagnostics_highlight_name)
    assert.is_true(opts.clickable_trunc_markers)
    local icons = require("config.icons").diagnostics
    assert.equals(
      table.concat({ icons.error .. 4, icons.warn .. 3, icons.info .. 2, icons.hint .. 1 }, " "),
      opts.diagnostics_indicator(10, "error", { error = 4, warning = 3, info = 2, hint = 1 })
    )
  end)

  it("uses the native cache without replacing the plugin getter", function()
    local opts = plugin.opts()
    assert.is_true(opts.options.diagnostics_cache)
    assert.is_nil(plugin.config) -- Lazy's standard setup(opts) path
    line.setup(opts)
    local items = {}
    for severity = 1, 4 do
      items[#items + 1] = { lnum = 0, col = 0, message = "probe", severity = severity }
    end
    vim.diagnostic.set(namespace, buffer, items)
    local summary = diagnostics.get(opts.options)[buffer]
    assert.same({ error = 1, warning = 1, info = 1, hint = 1 }, summary.errors)
    assert.equals(4, summary.count)
    assert.equals(original_get, diagnostics.get)
    assert.is_nil(package.loaded["config.bufferline_diagnostics"])
  end)

  it("reconciles a silent diagnostic change when a session reuses a buffer", function()
    line.setup(plugin.opts())
    local opts = require("bufferline.config").get().options
    vim.diagnostic.set(namespace, buffer, { { lnum = 0, col = 0, message = "before" } })
    assert.equals(1, diagnostics.get(opts)[buffer].count)
    -- A session loader can suppress DiagnosticChanged and OptionSet together.
    -- Neither switching buffer IDs nor a normal redraw should mask this case.
    vim.cmd(("noautocmd lua vim.diagnostic.reset(%d, %d)"):format(namespace, buffer))
    assert.same({}, vim.diagnostic.get(buffer, { namespace = namespace }))
    vim.api.nvim_exec_autocmds("SessionLoadPost", {})
    assert.equals(0, diagnostics.get(opts)[buffer].count)
  end)

  it("keeps the existing cache opt-out setting and cleans up on repeated setup", function()
    line.setup(plugin.opts())
    diagnostics.get(plugin.opts().options)
    assert.equals(2, #vim.api.nvim_get_autocmds({ group = "BufferlineDiagnosticCache" }))
    settings.configure({ ui = { bufferline_diagnostic_cache = false } })
    local opts = plugin.opts()
    assert.is_false(opts.options.diagnostics_cache)
    line.setup(opts)
    assert.equals(0, vim.fn.exists("#BufferlineDiagnosticCache"))
    settings.configure({ ui = { bufferline_diagnostic_cache = true } })
    line.setup(plugin.opts())
    diagnostics.get(plugin.opts().options)
    assert.equals(2, #vim.api.nvim_get_autocmds({ group = "BufferlineDiagnosticCache" }))
    assert.equals(original_get, diagnostics.get)
  end)
end)
