-- Register the editor's event handlers before Lazy loads filetype.lua.
-- A BufRead handler can run before Neovim knows the filetype. If a decision
-- must happen during the read, use vim.filetype.match() as in editing.lua.
-- Otherwise wait for FileType. Each module uses a named group so reloading
-- its handlers replaces the previous registrations.

require("config.autocmds.editing")
require("config.autocmds.bigfile")
require("config.autocmds.glue")
require("config.autocmds.folds")
require("config.autocmds.lsplog")
require("config.autocmds.swap")
