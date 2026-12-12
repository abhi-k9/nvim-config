-- Check before loading modules that use vim.hl.hl_op, vim.uri.from_buf or
-- nvim_win_resize. Keep the guard usable on older builds so the error is clear.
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
-- An explicit -u selects this file without adding its directory to runtimepath.
if vim.opt.rtp:get()[1] ~= config_root then vim.opt.rtp:prepend(config_root) end

-- Load machine settings before mappings and plugin specs. Apply local option
-- overrides after the shipped defaults, before Lazy reads the leader keys.
local settings = require("config.settings")
settings.bootstrap(config_root)
require("config.options")
settings.apply_options()
require("config.keymaps")
require("config.autocmds")
require("config.commands")
require("config.lazy")
require("config.health_reminder").setup()
