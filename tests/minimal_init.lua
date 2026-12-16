-- tests/run.lua starts each test editor with a temporary config directory.
-- Load the actual init.lua from that copy so the tests exercise the shipped
-- mappings and plugins. Lazy also provides the Plenary test runner.
local config = vim.fn.stdpath("config")
assert(config == vim.env.NVIM_TEST_CONFIG, "use tests/run.lua")
vim.opt.rtp:prepend(config)
-- Never import a developer's private machine configuration into the default suite.
vim.g.config_local_file = false

-- Specs exercise installers with controlled tasks. Real background builds in
-- every child would race over the same grammar checkout on a fresh CI runner.
vim.g.treesitter_auto_install = false

-- A second mapping for the same key and mode replaces the first. Record
-- each registration during startup so config_spec.lua can see collisions
-- that disappear from the final keymap table.
--
-- Intercept only nvim_set_keymap. vim.keymap.set calls it for global
-- mappings, so wrapping both functions would count each mapping twice.
-- Buffer-local bindings and callbacks scheduled after startup have separate
-- lifetimes and need their own tests.
_G.__config_keymap_registrations = {}
do
  local log = _G.__config_keymap_registrations
  -- Lazy replaces a placeholder mapping when a plugin loads. Tag those
  -- registrations so the spec can check Lazy's declarations separately.
  local from_lazy = false
  local function record(mode, lhs)
    from_lazy = false
    for level = 3, 12 do
      local info = debug.getinfo(level, "S")
      if not info then break end
      if info.source:find("lazy/core/handler", 1, true) then
        from_lazy = true
        break
      end
    end
    -- At this layer mode is always a single string; guard anyway.
    local modes = type(mode) == "table" and mode or { mode }
    for _, m in ipairs(modes) do
      log[#log + 1] = { mode = m, lhs = lhs, lazy = from_lazy }
    end
  end
  local orig_api = vim.api.nvim_set_keymap
  vim.api.nvim_set_keymap = function(...)
    local a = { ... }
    pcall(record, a[1], a[2])
    return orig_api(...)
  end
  _G.__config_keymap_restore = function()
    vim.api.nvim_set_keymap = orig_api
  end
end

-- The runner uses --noplugin to isolate the editor from user packages.
-- Enable plugin loading now because Lazy skips setup when this flag is off.
vim.go.loadplugins = true
dofile(config .. "/init.lua")
require("lazy").load({ plugins = { "plenary.nvim" } })

-- Keep the real plugin configuration, without provisioning tools from each
-- spec process when VimEnter fires. Explicit installer tests use controlled APIs.
local installer = package.loaded["mason-tool-installer"]
if installer then installer.setup({ run_on_start = false }) end

-- Stop recording before the event loop runs deferred plugin callbacks.
_G.__config_keymap_restore()
