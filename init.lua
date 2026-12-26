-- Start here when tracing startup. See docs/development/contributing.md
-- for a walkthrough from a keypress to the Lua code and its test.
--
-- Check the version before loading modules that use newer Neovim APIs.
-- Even an older editor must be able to display the reason startup stopped.
local MIN_NVIM = "0.13.0"
if vim.fn.has("nvim-" .. MIN_NVIM) == 0 then
  vim.api.nvim_echo({
    { ("This Neovim config requires Neovim >= %s.\n"):format(MIN_NVIM), "ErrorMsg" },
    { "Your version is older; startup aborted so nothing breaks confusingly.", "WarningMsg" },
  }, true, {})
  return
end
-- :checkhealth config reports the same version floor.
vim.g.config_min_nvim = MIN_NVIM

local config_root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
-- Neovim can resolve a directory link before it runs init.lua. Keep the
-- profile's spelling when it leads to this same checkout. A plain link
-- lets native runtime searches avoid glob syntax in the physical path.
local profile = vim.fn.stdpath("config")
if config_root ~= profile then
  local target = vim.uv.fs_realpath(profile)
  if target and target == vim.uv.fs_realpath(config_root) then config_root = profile end
end

-- An explicit -u selects this file without adding its directory to runtimepath.
local runtime_path = dofile(config_root .. "/lua/config/runtime_path.lua")
local entry = runtime_path(config_root)
if vim.opt.rtp:get()[1] ~= entry then vim.opt.rtp:prepend(entry) end

-- Capture any options set before startup and load local globals first.
-- Apply the shipped defaults, then restore explicit choices. Leader keys
-- must be final by the time the first mapping is registered.
local settings = require("config.settings")
settings.bootstrap(config_root)
-- Resolve this once, before Lazy can bootstrap. The portable launcher sets
-- the environment only for its own process. A regular profile can opt in
-- through globals.nvim_offline in local.lua or local.json.
if vim.env.NVIM_OFFLINE == "1" then vim.g.nvim_offline = true end
if vim.g.nvim_offline then
  -- A partial clone can otherwise fetch objects even during a local Git read.
  vim.env.GIT_NO_LAZY_FETCH = "1"
end
require("config.options")
settings.apply_options()
-- Keep basic editing, events and help available if Lazy cannot install.
require("config.keymaps")
require("config.autocmds")
require("config.commands")
-- Lazy imports lua/plugins/*.lua. Each spec chooses when its plugin loads.
require("config.lazy")
require("config.health_reminder").setup()
