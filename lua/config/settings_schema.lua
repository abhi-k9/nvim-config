-- On-demand inventory of host settings. Defaults describe consumer behavior,
-- never supply runtime values. Leave plugin-owned dictionaries open and opaque.
local M = { fields = {}, children = {} }

local function add(path, kind, default, timing, fallbacks)
  M.fields[path] = { kind = kind, default = default, timing = timing, fallbacks = fallbacks }
  while path ~= "" do
    local parent, key = path:match("^(.*)%.([^.]+)$")
    parent, key = parent or "", key or path
    M.children[parent] = M.children[parent] or {}
    M.children[parent][key] = path
    path = parent
  end
end

add("options", "dictionary", "host options", "startup")
add("globals", "dictionary", "host globals", "startup")
add("plugins", "list", "no extra specs", "startup")
add("mappings.navigation", "boolean", true, "startup")
add("retention.log_max_bytes", "limit", 20 * 1024 * 1024, "startup")
add("retention.views_days", "limit", 90, "startup")

add("big_file.recovery", "never|on_edit|always", "never", "file read")
add("editing.trim_whitespace", "predicate", true, "write")
add("editing.trim_skip_filetypes", "strings", "markdown, diff", "write")
add("editing.format_on_save", "boolean", false, "write")
add("editing.continue_comments", "boolean", false, "buffer event")
add("editing.cpp_cindent_from", "threshold", 5000, "indentation")
add("editing.equalize_windows", "boolean", true, "resize")
add("editing.prose_undo", "toggle", true, "FileType")
add("editing.prose_undo.enabled", "boolean", true, "FileType")
add("editing.prose_undo.filetypes", "strings", "markdown, text, gitcommit", "FileType")
add("editing.prose_undo.chars", "characters", ", . ! ? ; :", "FileType")

add("ui.icons", "boolean", true, "startup")
add("ui.reduced_motion", "boolean", false, "UI setup")
add("ui.winbar", "boolean", true, "window event")
add("ui.scrollbar", "boolean", true, "startup")
add("ui.colorscheme", "text", "catppuccin", "startup")
add("ui.bufferline_diagnostic_cache", "boolean", true, "Bufferline setup")
add("images.enabled", "boolean", false, "setup and invocation")
add("images.fallback", "external|notify", "external", "invocation")
add("images.timeout_ms", "timeout", 15000, "invocation")
add("explorer.auto_open", "boolean", true, "startup")
add("explorer.scope_filter", "boolean", false, "Neo-tree setup")
add("explorer.scope_markers", "toggle", false, "Neo-tree setup")
add("explorer.scope_markers.enabled", "boolean", false, "Neo-tree setup")
add("explorer.scope_markers.marker", "string", "-", "Neo-tree setup")
add("explorer.scope_markers.dim", "boolean", true, "Neo-tree setup")
add("explorer.scope_markers.highlight", "text", "NeoTreeDimText", "Neo-tree setup")
add("explorer.scope_markers.show_scope", "boolean", true, "Neo-tree setup")
add("explorer.scope_markers.debounce_ms", "delay", 100, "Neo-tree setup")

add("sessions.global_buffers", "boolean", false, "startup")
add("sessions.auto_save", "boolean", true, "session setup")
add("sessions.auto_restore", "boolean", true, "session setup")
add("sessions.min_tabs", "threshold", 2, "autosave")
add("sessions.min_files", "threshold", 2, "autosave")
add("sessions.suppress", "function", "none", "invocation")
add("sessions.suppressed_dirs", "names", "built-in exclusions", "session setup")

add("project.root", "root", "global cwd", "invocation", { "scoper.project.root" })
add("scoper.project.root", "scope_root", "project resolver", "setup and invocation")
add("scoper.executable", "optional_path", false, "Scoper setup")
add("scoper.default_excludes", "strings", "node_modules, .git, target", "Scoper setup")
add(
  "scoper.lsp.mode",
  "disabled|native|selected|filtered",
  "filtered unless clangd off",
  "Scoper setup"
)
add("scoper.lsp.clangd", "boolean", "true unless mode set", "Scoper setup")

local search = require("config.search")
add("search.root", "root", search.root_policy("find", {}), "invocation")
for _, kind in ipairs({ "find", "grep", "replace" }) do
  add(
    "search." .. kind .. "_root",
    "root",
    search.root_policy(kind, {}),
    "invocation",
    { "search.root" }
  )
end
local visibility = { "hidden", "respect_gitignore", "follow_links", "exclude_dirs" }
for _, field in ipairs(visibility) do
  local kind = field == "exclude_dirs" and "directories" or "boolean"
  add("search." .. field, kind, "per backend", "setup and invocation")
  add("search.fzf." .. field, kind, "legacy alias", "invocation")
end
for _, backend in ipairs({ "telescope", "alternate", "explorer" }) do
  local find, grep = search.visibility(backend, "find", {}), search.visibility(backend, "grep", {})
  for _, field in ipairs(visibility) do
    local common = "search." .. field
    local default = find[field]
    if type(default) == "table" then
      default = table.concat(default, ", ")
    elseif default ~= grep[field] then
      default = "find " .. tostring(default) .. ", grep " .. tostring(grep[field])
    end
    -- Only the alternate picker consults the old FZF key. Reporting the
    -- alias itself must not make it look set by a shared visibility rule.
    local fallbacks = backend == "alternate" and { "search.fzf." .. field, common } or { common }
    local timing = backend == "explorer" and "startup" or "invocation"
    if backend == "explorer" and field == "follow_links" then
      timing, fallbacks = "unused by Neo-tree", nil
      default = "Neo-tree policy"
    end
    add("search." .. backend .. "." .. field, M.fields[common].kind, default, timing, fallbacks)
  end
end

add("tools.servers", "servers", "mason.lua server list", "startup")
add("tools.packages", "packages", "mason.lua package list", "startup")
add("tools.parsers", "names", "treesitter.lua parser list", "startup")
add("tools.parsers_on_demand", "boolean", true, "FileType")
add("tools.development", "boolean", "LuaLS or StyLua selected", "health")
add("tools.formatters", "dictionary", "Conform defaults", "Conform setup")
add("tools.executables", "dictionary", "system lookup", "setup and invocation")
add("tools.executables.compiler", "text", "CC or system lookup", "build")
add("tools.executables.python", "optional_path", false, "health")
add("tools.executables.vswhere", "text", "Visual Studio Installer", "Windows probe")
add("tools.native_sorter_build", "optional_resolver", "detect toolchain", "startup")
add("lsp.servers", "dictionary", "shipped servers", "LSP setup")
add("lsp.python.ruff_hover", "boolean", "unless Pyright selected", "LSP setup")
add("lsp.python.organize_imports", "ruff|pyright|none", "first selected in order", "LSP setup")
add("lsp.python.type_checking", "basic|strict|off", "basic", "LSP setup")

add("debug.root", "root", "cwd", "invocation")
add("debug.launch_file", "optional_resolver", ".vscode/launch.json", "invocation")
add("debug.pause_pick_thread", "boolean", false, "DAP setup")
add("debug.fallbacks", "boolean", true, "DAP setup")
add("debug.adapters", "dictionary", "shipped adapters", "DAP setup")
add("debug.configurations", "dictionary", "shipped configurations", "DAP setup")
add("debug.configure", "function", "none", "DAP setup")
add("debug.mason_root", "text", "Mason installation", "DAP setup")
add("debug.mimode", "gdb|lldb", vim.fn.has("mac") == 1 and "lldb" or "gdb", "DAP setup")
add("debug.codelldb_terminal", "console|integrated|external", "console", "DAP setup")
add("debug.codelldb_init_commands", "strings", "disable symbol preloading", "DAP setup")
add("debug.python", "resolver", "environment or PATH", "invocation")
add("debug.auto_open_ui", "boolean", true, "DAP lifecycle")
add("debug.auto_close_ui", "boolean", true, "DAP setup")
add("terminal.shell", "resolver", "Neovim shell", "invocation")
add("terminal.lazygit_per_project", "boolean", false, "invocation")

-- Host-owned fields coexist with plugin and machine-specific extensions.
M.open =
  { scoper = true, ["scoper.project"] = true, ["scoper.lsp"] = true, ["tools.executables"] = true }

-- The schema is static. Build the command completion order once, on first
-- inspection. Values and project ownership still come from each fresh report.
local keys = vim.tbl_extend("force", M.fields, M.children)
keys[""] = nil
M.paths = vim.tbl_keys(keys)
table.sort(M.paths)

return M
