-- Defaults for the shared config. init.lua applies local option overrides
-- after this file. Set the leader keys first because Neovim expands them
-- when each mapping is registered. Respect any preconfigured values.
-- stylua: ignore start
if vim.g.mapleader == nil then vim.g.mapleader = " " end
if vim.g.maplocalleader == nil then vim.g.maplocalleader = "\\" end
-- stylua: ignore end

-- ---------------------------------------------------------------------------
-- Neo-tree handles directory navigation. Guard both netrw entry points
-- before lazy.nvim starts so the same policy applies if bootstrap fails.
-- ---------------------------------------------------------------------------
vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1

-- ---------------------------------------------------------------------------
-- UI
-- ---------------------------------------------------------------------------
local opt = vim.opt

-- stylua: ignore start
opt.number = true             -- show absolute line number on current line
opt.relativenumber = true     -- relative numbers everywhere else (great for j/k motions)
opt.cursorline = true         -- highlight the line the cursor is on
opt.signcolumn = "yes"        -- always show the sign column; avoids text jumping when diagnostics appear
opt.scrolloff = 8             -- keep 8 lines visible above/below the cursor
opt.sidescrolloff = 8         -- same, horizontally
opt.wrap = false              -- don't soft-wrap long lines by default
opt.linebreak = true          -- if wrap is enabled, break at word boundaries
opt.showmode = false          -- lualine already shows the mode; hide the native one
opt.pumheight = 12            -- max items shown in completion popup
opt.laststatus = 3            -- single global statusline (looks better with splits)
opt.splitbelow = true         -- horizontal splits open below
opt.splitright = true         -- vertical splits open to the right
opt.splitkeep = "screen"      -- keep text on-screen position stable when splitting
opt.fillchars = {             -- nicer separators / fold characters
  eob = " ",                  -- hide ~ on empty lines past EOF
  fold = " ",
  foldopen = "▾",             -- glyph next to an open fold
  foldsep = "│",              -- vertical separator between folds
  foldclose = "▸",            -- glyph next to a closed fold
}
-- stylua: ignore end
opt.list = true -- show some invisible characters
opt.listchars = { tab = "» ", trail = "·", nbsp = "␣" }
-- Most floating windows inherit this border. Set a plugin-specific border
-- only when the plugin ignores winborder.
opt.winborder = "rounded"

-- ---------------------------------------------------------------------------
-- Editing / indentation
-- ---------------------------------------------------------------------------
-- stylua: ignore start
opt.expandtab = true          -- tabs insert spaces
opt.shiftwidth = 2            -- 2 spaces per indent level
opt.tabstop = 2               -- a real tab counts as 2 columns
opt.softtabstop = 2           -- backspace deletes 2 spaces at a time
-- stylua: ignore end
-- Leave smartindent off. Its C rules can move a leading # to column one
-- in files that have no filetype-specific indentation.
opt.breakindent = true -- wrapped lines keep their indent (cosmetic)

-- ---------------------------------------------------------------------------
-- Search
-- ---------------------------------------------------------------------------
-- stylua: ignore start
opt.ignorecase = true         -- case-insensitive search...
opt.smartcase = true          -- ...unless the pattern has uppercase
opt.inccommand = "split"      -- live-preview :s/.../.../ in a split
-- stylua: ignore end

-- ---------------------------------------------------------------------------
-- Files & undo
-- ---------------------------------------------------------------------------
-- Swaps support crash recovery and warn about concurrent edits.
-- autocmds/swap.lua handles collisions. For large files, big_file.recovery
-- controls whether swap stays enabled or starts on the first edit.
opt.swapfile = true
opt.undofile = true -- persistent undo across sessions (stdpath("state")/undo)
-- 'updatetime' also sets how often the swap file is flushed to disk.
-- stylua: ignore start
opt.updatetime = 250          -- faster CursorHold (gitsigns / LSP hovers)
opt.timeoutlen = 400          -- ambiguous-keymap wait; which-key has its own delay
-- stylua: ignore end

-- ---------------------------------------------------------------------------
-- Clipboard
-- ---------------------------------------------------------------------------
-- Use "+y and "+p to share text with other applications. Leaving the
-- clipboard separate keeps ordinary deletes from replacing copied text.
-- To share all unnamed register operations, set clipboard = "unnamedplus"
-- in the local options table.

-- ---------------------------------------------------------------------------
-- Folding defaults before nvim-ufo attaches
-- ---------------------------------------------------------------------------
-- stylua: ignore start
opt.foldcolumn = "1"          -- show a small column for fold markers
opt.foldlevel = 99            -- start with everything unfolded
-- stylua: ignore end
opt.foldlevelstart = 99

-- View files store only folds. autocmds/folds.lua restores the live cursor
-- and scroll position after running the fold commands in a saved view.
opt.viewoptions = { "folds" }

-- ---------------------------------------------------------------------------
-- Sessions
-- ---------------------------------------------------------------------------
-- Restore filetypes via localoptions so language tools can reattach.
-- Leave global options to startup and folds to the per-file views above.
opt.sessionoptions = {
  "blank",
  "buffers",
  "curdir",
  "help",
  "tabpages",
  "winsize",
  "winpos",
  "localoptions",
  -- scope.nvim saves per-tab buffer membership in a global variable.
  -- Omit terminals because a session cannot restart their processes.
  "globals",
}

-- ---------------------------------------------------------------------------
-- Mouse + misc
-- ---------------------------------------------------------------------------
-- stylua: ignore start
opt.mouse = "a"               -- mouse in all modes (resize splits, etc.)
opt.confirm = true            -- ask to save instead of failing on :q with changes
-- stylua: ignore end

-- health_reminder.lua checks the interval at startup and on focus.
-- Set the number of days to zero to disable reminders.
if vim.g.tooling_reminder_days == nil then vim.g.tooling_reminder_days = 30 end

-- A new jump after Ctrl-o discards the forward history. Append the flag
-- to preserve the other jumpoptions supplied by Neovim.
opt.jumpoptions:append("stack")
opt.completeopt = { "menu", "menuone", "noselect" } -- nicer completion behavior
-- stylua: ignore start
opt.shortmess:append("c")     -- don't pass messages to ins-completion-menu
opt.shortmess:append("I")     -- no intro screen
opt.spelllang = { "en_us" }   -- toggle with `:set spell`
opt.virtualedit = "block"     -- visual-block mode can move past EOL (handy for column edits)
-- stylua: ignore end
-- Filetype plugins can reset formatoptions, so autocmds/editing.lua
-- applies the comment continuation policy on FileType.
--
-- Limit regex highlighting work on long lines such as minified code.
opt.synmaxcol = 240

-- ---------------------------------------------------------------------------
-- Optional project startup files
-- ---------------------------------------------------------------------------
-- Enabling options.exrc in local.lua lets Neovim look for .nvim.lua,
-- .nvimrc or .exrc in the current directory and its parents. A trusted
-- file in your home directory can affect every project below it.
-- Review the file before trusting it. Trusted code runs with your full
-- permissions. Edits require fresh approval. Use :trust ++remove to revoke.
opt.exrc = false
