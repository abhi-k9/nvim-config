-- ~/.config/nvim/init.lua
--
-- Neovim configuration entry point. The hard MINIMUM Neovim version is
-- enforced by the guard below; :checkhealth config reads it from
-- vim.g.config_min_nvim. README.md, the health fallback and CI documentation
-- repeat the floor; keep them aligned. CI runs the spec suites on this version.
--
-- Loading order matters:
--   0. version guard – abort early (before any require) if Neovim is too old,
--                     so a missing API surfaces as one clear message
--                     instead of a confusing mid-load stack trace.
--   1. settings     – capture pre-set options, load optional machine-local settings
--                     and apply globals before mappings or plugins exist.
--   2. options      – apply shipped options, then captured/local overrides
--                     (e.g. mapleader must be set before Lazy reads specs).
--   3. keymaps      – global, non-plugin keymaps.
--   4. autocmds     – autocommands (e.g. highlight on yank).
--   5. diagnostics  – registers the :DiagnosticDump command. The command
--                     body inspects already-loaded modules on demand so taking
--                     a snapshot does not start a debugger or plugin manager.
--   6. commands     – on-demand workspace, guide and launch commands; plugin
--                     availability is checked when an integration is used.
--   7. lazy         – bootstraps lazy.nvim and imports `lua/plugins/*.lua`.
--   8. health reminder – periodic, persisted prompt to review optional tools.
--
-- Each file under lua/config/ and lua/plugins/ is heavily commented; start
-- there if you want to tweak something.

-- ---------------------------------------------------------------------------
-- Minimum Neovim version.
--
-- The config uses vim.hl.hl_op, vim.uri.from_buf and nvim_win_resize.
--
-- The failure branch deliberately uses only ancient-safe APIs (plain
-- nvim_echo, no vim.version()) — it runs precisely because the user is on an
-- old build, so it can't assume any recent function exists — and `return`s
-- out of init.lua before a single plugin spec is read.
-- ---------------------------------------------------------------------------
local MIN_NVIM = "0.13.0"
if vim.fn.has("nvim-" .. MIN_NVIM) == 0 then
  vim.api.nvim_echo({
    { ("This Neovim config requires Neovim >= %s.\n"):format(MIN_NVIM), "ErrorMsg" },
    { "Your version is older; startup aborted so nothing breaks confusingly.", "WarningMsg" },
  }, true, {})
  return
end
-- Published (read-only by convention) so :checkhealth config reports the
-- SAME floor instead of restating the number.
vim.g.config_min_nvim = MIN_NVIM

local config_root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
-- An explicit -u selects this file without adding its directory to runtimepath.
if vim.opt.rtp:get()[1] ~= config_root then vim.opt.rtp:prepend(config_root) end
local settings = require("config.settings")
settings.bootstrap(config_root)
require("config.options")
settings.apply_options()
require("config.keymaps")
require("config.autocmds")
require("config.commands")
require("config.lazy")
require("config.health_reminder").setup()
