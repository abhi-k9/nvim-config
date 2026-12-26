-- Install lazy.nvim on first use, then load plugin definitions from
-- lua/plugins/. The manager lives in the data directory for this profile.
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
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
        "Start with scripts/nvim-profile.py. See :ConfigHelp install for instructions."
      )
      return
    end
  end
end

local function manager_installed()
  return vim.fn.filereadable(lazypath .. "/lua/lazy/init.lua") == 1
end

local download_recovery =
  "Fix the download problem and restart Neovim, or open the offline seed guide with :ConfigHelp offline"

local function clone_manager(migrate)
  if vim.fn.executable("git") == 0 then
    bootstrap_failed("git is not on PATH; it is needed to download lazy.nvim.", download_recovery)
    return
  end
  -- Lazy cannot restore itself before it starts. When the checkout has
  -- a lockfile, validate and check out its manager pin before running Lua
  -- from the clone. A missing lockfile falls back to the main branch.
  local commit
  local stat, stat_error, code = vim.uv.fs_stat(lockfile)
  if not stat and code ~= "ENOENT" then
    bootstrap_failed("Cannot inspect plugin lockfile: " .. tostring(stat_error))
    return
  end
  if stat then
    if stat.type ~= "file" then
      bootstrap_failed("Expected a regular plugin lockfile: " .. lockfile)
      return
    end
    local ok, lock = pcall(function()
      return vim.json.decode(table.concat(vim.fn.readfile(lockfile), "\n"))
    end)
    if not ok or type(lock) ~= "table" then
      bootstrap_failed("Cannot read a valid plugin lockfile: " .. lockfile)
      return
    end
    local manager = lock["lazy.nvim"]
    commit = type(manager) == "table" and manager.commit or nil
    if type(commit) ~= "string" or #commit ~= 40 or not commit:match("^%x+$") then
      bootstrap_failed("Missing or invalid lazy.nvim commit in " .. lockfile)
      return
    end
  end
  local lazyrepo = "https://github.com/abhi-k9/lazy.nvim.git"
  -- Two editors may start at once. Give each clone a private directory
  -- and move it into place only after verifying the checkout.
  local staging = lazypath .. ".tmp-" .. vim.fn.getpid() .. "-" .. vim.uv.hrtime()
  local git = dofile(config_root .. "/lua/config/install_git.lua")
  local out, success = git({
    "git",
    "clone",
    "--filter=blob:none",
    "--origin=origin",
    "--branch=main",
    lazyrepo,
    staging,
  })
  if not success then
    vim.fn.delete(staging, "rf")
    if migrate or not manager_installed() then
      bootstrap_failed("git clone " .. lazyrepo .. " failed:\n" .. out, download_recovery)
      return
    end
  else
    if commit then
      out, success = git({ "git", "-C", staging, "checkout", "--detach", commit })
      if not success then
        vim.fn.delete(staging, "rf")
        bootstrap_failed("Cannot check out locked lazy.nvim commit " .. commit .. ":\n" .. out)
        return
      end
    end
    if vim.fn.filereadable(staging .. "/lua/lazy/init.lua") ~= 1 then
      vim.fn.delete(staging, "rf")
      bootstrap_failed("The cloned lazy.nvim checkout is incomplete")
      return
    end
    -- Leave existing paths alone. If another editor installed Lazy
    -- between the existence check and the rename, reuse its checkout.
    local published, err
    if migrate then
      published, err = migrate(staging)
    elseif not vim.uv.fs_lstat(lazypath) then
      published, err = vim.uv.fs_rename(staging, lazypath)
    end
    vim.fn.delete(staging, "rf")
    if not published and (migrate or not manager_installed()) then
      bootstrap_failed(
        "Cannot publish lazy.nvim checkout: " .. (err or "destination already exists")
      )
      return
    end
  end
  return true
end

local guard = vim.fn.stdpath("data") .. "/lazy-migration.lock"
local recovery =
  "Close other editors and see :ConfigHelp manager for migration and backup recovery."
if vim.uv.fs_lstat(guard) then
  bootstrap_failed("Manager migration in progress or interrupted: " .. guard, recovery)
  return
end
if
  manager_installed()
  and not vim.g.nvim_offline
  and not vim.uv.fs_stat(lazypath .. "/doc/lazy-fork.txt")
  and vim.uv.fs_lstat(lazypath .. "/.git")
then
  local migrate = dofile(config_root .. "/lua/config/lazy_migration.lua")
  local git = dofile(config_root .. "/lua/config/install_git.lua")
  local ok, err = migrate(lazypath, guard, git, clone_manager)
  if not ok then
    bootstrap_failed(tostring(err) .. ": " .. lazypath, recovery)
    return
  end
end

if not manager_installed() then
  local entry, err, code = vim.uv.fs_lstat(lazypath)
  if not entry then
    if code ~= "ENOENT" then
      bootstrap_failed("Cannot inspect lazy.nvim checkout: " .. tostring(err))
      return
    end
    if vim.g.nvim_offline then
      bootstrap_failed(
        "Offline mode requires a prepared lazy.nvim checkout.",
        "Run :ConfigHelp offline to install the matching seed."
      )
      return
    end
    if not clone_manager() then return end
  end
  -- A concurrent start may have published a complete manager since our first
  -- read. Never clone over an existing entry, including a dangling symlink.
  if not manager_installed() then
    bootstrap_failed(
      "Existing lazy.nvim checkout is incomplete: " .. lazypath,
      "Close editors using this data directory, move the incomplete checkout aside, then restart Neovim."
    )
    return
  end
end
-- Lazy handles subsequent runtimepath rebuilds. This first require still
-- goes through Neovim's built-in module search, before Lazy can help.
local runtime_path = dofile(config_root .. "/lua/config/runtime_path.lua")
vim.opt.rtp:prepend(runtime_path(lazypath))

-- Lazy rebuilds runtimepath using existing directories. Create the parser
-- destination before setup so the first asynchronous install is visible
-- in this session. A read-only profile can still use the bundled parsers.
pcall(vim.fn.mkdir, vim.fs.joinpath(vim.fn.stdpath("data"), "site"), "p")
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
    -- During installation, try Catppuccin and fall back to the built-in Habamax.
    colorscheme = { "catppuccin", "habamax" },
  },
  checker = {
    -- stylua: ignore start
    enabled = not vim.g.nvim_offline, -- periodically check for plugin updates
    notify  = false, -- ...but don't pop up about them
    -- stylua: ignore end
    frequency = 86400, -- once a day
  },
  change_detection = {
    -- stylua: ignore start
    enabled = true,
    notify  = false,
    -- stylua: ignore end
  },
  performance = {
    rtp = {
      -- Lazy resets runtimepath during setup. Keep the checkout on it so
      -- a first install can reload specs even when started with -u.
      paths = { config_root },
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
