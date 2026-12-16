-- Luacheck checks the config, Lua scripts and tests. Keep vim and the
-- test framework functions read-only. Allow writes to the option and
-- variable tables listed below, with narrow exceptions for API wrappers.

std = "luajit"

read_globals = {
  "vim",
  "describe", "it", "before_each", "after_each", "setup", "teardown",
  "pending", "finally", "assert", "spy", "stub", "mock",
}

globals = {
  "vim.g", "vim.b", "vim.w", "vim.t", "vim.v", "vim.env",
  "vim.o", "vim.go", "vim.bo", "vim.wo",
  "vim.opt", "vim.opt_local", "vim.opt_global",
}

-- StyLua handles line length. An underscore marks an unused argument.
ignore = {
  "212/_.*",   -- unused argument starting with _
  "631",       -- line too long
}

-- The specs stub vim.notify, vim.fn.input and vim.api.nvim_set_keymap, then
-- restore them.
files["tests/*.lua"] = {
  ignore = { "122" },
}

-- The big-file policy guards both entry points used to start or attach an LSP client.
files["lua/config/bigfile_lsp.lua"] = {
  globals = { "vim.lsp.start", "vim.lsp.buf_attach_client" },
  read_globals = { "vim.lsp.get_clients", "vim.lsp.buf_detach_client" },
}

-- These documented adapters intentionally replace exactly one public API.
-- Keep the rest of vim read-only so unrelated accidental writes still fail.
files["lua/plugins/editor.lua"] = {
  globals = { "vim.filetype.get_option" },
}
files["lua/config/selector.lua"] = {
  globals = { "vim.ui.select" },
}

exclude_files = {
  ".luarocks/",
}
