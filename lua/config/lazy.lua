-- Install lazy.nvim on first use, then load plugin definitions from
-- lua/plugins/. The manager lives in the data directory for this profile.
local data = vim.fn.stdpath("data")
local lazypath = data .. "/lazy/lazy.nvim"
-- Tests and `nvim -u /path/to/init.lua` can load this config outside
-- stdpath("config"). Keep the lock beside the source in those cases too.
local config_root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local lockfile = config_root .. "/lazy-lock.json"

-- The core mappings and commands already work. If setup fails, leave the
-- editor usable so the user can read :ConfigHelp offline and retry later.
local function bootstrap_failed(msg, recovery)
  vim.api.nvim_echo({
    { "lazy.nvim bootstrap failed — starting WITHOUT plugins.\n", "ErrorMsg" },
    { msg, "WarningMsg" },
    { "\n" .. (recovery or "Fix the reported problem, then restart Neovim."), "Normal" },
  }, true, {})
end

-- Even after a literal runtimepath lookup, Neovim 0.13's Lua loader
-- normalizes directories again. A defined $NAME can redirect that scan.
-- Check before cloning or migrating so recovery never needs to undo it.
for _, path in ipairs({ config_root, lazypath }) do
  for name in path:gmatch("%${?([%w_]+)") do
    if vim.env[name] then
      bootstrap_failed(
        "Neovim can expand $" .. name .. " in " .. path,
        "Start with scripts/nvim-profile.py. See :ConfigHelp launcher for instructions."
      )
      return
    end
  end
end

local function installed(dir)
  return vim.fn.filereadable(dir .. "/lua/lazy/init.lua") == 1
end

local guard = data .. "/lazy-migration.lock"
local recovery =
  "Close other editors and see :ConfigHelp manager for migration and backup recovery."

-- Decide whether any Git work is necessary before loading the installer.
-- The fork ships its own help file. A Git checkout without that marker
-- needs the stricter origin, revision and ownership checks in lazy_migration.
local function prepare_manager()
  if vim.uv.fs_lstat(guard) then
    return false, "Manager migration in progress or interrupted: " .. guard, recovery
  end
  local present = installed(lazypath)
  if
    present
    and (
      vim.g.nvim_offline
      or vim.uv.fs_stat(lazypath .. "/doc/lazy-fork.txt")
      or not vim.uv.fs_lstat(lazypath .. "/.git")
    )
  then
    return true
  end

  if not present then
    -- lstat also sees dangling links. Never clone over an existing entry.
    local entry, err, code = vim.uv.fs_lstat(lazypath)
    if entry then
      if installed(lazypath) then return true end -- Another editor just finished.
      return false,
        "Existing lazy.nvim checkout is incomplete: " .. lazypath,
        "Close editors using this data directory, move the incomplete checkout aside, then restart Neovim."
    end
    if code ~= "ENOENT" then
      return false, "Cannot inspect lazy.nvim checkout: " .. tostring(err)
    end
    if vim.g.nvim_offline then
      return false,
        "Offline mode requires a prepared lazy.nvim checkout.",
        "Run :ConfigHelp offline to install the matching seed."
    end
  end

  local clone = dofile(config_root .. "/lua/config/lazy_install.lua")
  local manager = {
    dir = lazypath,
    url = "https://github.com/abhi-k9/lazy.nvim.git",
    lockfile = lockfile,
    git = dofile(config_root .. "/lua/config/install_git.lua"),
    installed = installed,
  }
  if present then
    local migrate = dofile(config_root .. "/lua/config/lazy_migration.lua")
    local ok, err = migrate(lazypath, guard, manager.git, function(publish)
      return clone(manager, publish)
    end)
    if not ok then return false, tostring(err) .. ": " .. lazypath, recovery end
  else
    local ok, err = clone(manager)
    if not ok then return false, err, "Check the download or open :ConfigHelp offline." end
  end
  if not installed(lazypath) then
    return false, "Manager missing after installation: " .. lazypath
  end
  return true
end

local ready, problem, advice = prepare_manager()
if not ready then
  bootstrap_failed(problem, advice)
  return
end

-- Lazy handles subsequent runtimepath rebuilds. This first require still
-- goes through Neovim's built-in module search, before Lazy can help.
local runtime_path = dofile(config_root .. "/lua/config/runtime_path.lua")
vim.opt.rtp:prepend(runtime_path(lazypath))

-- Neovim caches which runtime directories exist on its first search.
-- Create the parser destination before that search so a later install is
-- visible immediately. Read-only profiles can still use bundled parsers.
pcall(vim.fn.mkdir, vim.fs.joinpath(data, "site"), "p")
local options = {
  lockfile = lockfile,
  -- No plugin needs LuaRocks. Avoid installing and checking a second toolchain.
  rocks = { enabled = false },
  spec = {
    -- Declare plugin load order through dependencies in the individual specs.
    { import = "plugins" },
    -- Machine-local spec overrides are last, after shipped defaults.
    require("config.settings").plugin_specs(),
  },
  defaults = {
    -- Top-level specs without a trigger load at startup. Use event, cmd,
    -- ft or keys to load on demand, or lazy = true for an explicit require.
    lazy = false,
    version = false, -- follow branch commits unless a spec selects a release or commit
  },
  install = {
    missing = not vim.g.nvim_offline,
    -- Pulls can mix new pins with older installed checkouts until :Lazy restore.
    write_lockfile = false,
    -- Lazy appends its own built-in fallback.
    colorscheme = { "catppuccin" },
  },
  checker = {
    enabled = not vim.g.nvim_offline,
    notify = false,
    frequency = 86400, -- once a day
  },
  change_detection = { enabled = true, notify = false },
  performance = {
    rtp = {
      -- Lazy already includes the profile. An external -u checkout also
      -- needs its own path when installation triggers a second spec scan.
      paths = config_root ~= vim.fn.stdpath("config") and { config_root } or {},
      -- These names match runtime/plugin filenames without extensions.
      -- Keep the built-in ZIP reader, matchit and matchparen available.
      disabled_plugins = { "gzip", "tarPlugin", "tutor" },
    },
  },
  ui = {
    border = "rounded", -- lazy.nvim doesn't inherit 'winborder'
  },
}

require("lazy").setup(options)

vim.keymap.set("n", "<leader>L", "<cmd>Lazy<cr>", { desc = "Lazy.nvim UI" })
