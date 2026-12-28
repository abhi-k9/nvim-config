# Per-project Scoper configuration

For personal use, [create a scope in Neovim](../getting-started/quick-start.md#scope-a-large-project).
Scoper saves it automatically. To share defaults, place `.scoper.json` in the
**Project** directory shown by `:ScoperShow`. This defaults to the global
working directory, which can differ from the Git root. Scoper reads that
file without searching parent directories or executing project-local Lua.

## Quick start

1. [ ] Run `:ScoperShow`. Check that **Project**, the scope and the selected
   build match the project you plan to share. Press `q` to return.
2. [ ] Run `:ScoperConfigExport` to write the current settings and scopes into
   `.scoper.json`. Look for the file directly under **Project**. If it
   already exists, the command stops. Review it before editing.
3. [ ] Review the exported paths before sharing the file. Replace any
   machine-specific build directories with paths your team can use.
   Check that the file contains only the scopes you intend to share.
4. [ ] After saving, run `:ScoperConfigReload`. Check for [validation errors](#failure-handling)
   in `:messages` and the effective build in `:ScoperShow`. An ordinary
   reload preserves [personal scope selections](#commands-and-ownership).
   To check initial scopes, open the project in a fresh profile.

This example gives a new project one C++ scope and a build database under
`build/`. The scope omits generated code.

```json
{
  "version": 1,
  "settings": {
    "default_excludes": ["**/build/**", "**/vendor/**"],
    "picker": "auto",
    "compilation_database": { "path": "build/compile_commands.json" },
    "lsp": { "mode": "filtered", "startup": "prepare", "watch": true }
  },
  "scopes": {
    "cpp": { "include": ["**/*.{cpp,hpp}"], "exclude": ["**/generated/**"] }
  },
  "active": "cpp",
  "enabled": true
}
```

Paths resolve against the configured root. Use `/` on Windows too. Scope
patterns use [globs](glob-cheatsheet.md). Empty includes admit everything before
applying exclusions. JSON requires double quotes and does not support comments.

## Commands and ownership

| Command | Effect |
| --- | --- |
| `:ScoperConfigExport` | Create `.scoper.json` only if the file is absent. |
| `:ScoperConfigExport!` | Explicitly replace an existing regular config file. |
| `:ScoperConfigReload` | Read settings again and retain current scope definitions and selections. |
| `:ScoperConfigReload!` | Also apply configured scope definitions, active scope and enabled state. |
| `:ScoperReload` | Resolve the root again and reload personal state. A root switch also loads the new project settings. |

Settings load at setup, when the configured root changes, and on explicit config
reload. An explicit reload resolves the root once for both the JSON file and
personal state, including when a custom resolver changes without a directory
change. Editing the file does not trigger a watcher. Ordinary Scoper commands
save [personal state](../workflows/state-files.md#scoper) under
`stdpath("data")/scoper/` by default. A nonempty `SCOPER_STATE_DIR`
overrides that location. Check `:echo $SCOPER_STATE_DIR` if two profiles
unexpectedly share selections. Only an explicit export writes `.scoper.json`.

Reloading a changed database selection in `selected` or `filtered` mode also
restarts affected running clangd clients with the updated command. Updating the
launch settings alone would only affect future clients.

**Why didn't a changed scope appear?** The file supplies initial scopes
for projects without saved state. Your saved scopes take priority.
`:ScoperConfigReload!` replaces matching named definitions and keeps any
local scopes omitted from the file. It changes `active` and `enabled` only
when the file supplies them. Unsaved edits block this import. Follow the
[recovery steps](scoper-core-notes.md#persistence-and-conflict-recovery)
before trying again. A refused import leaves your running settings and
local edits intact.

A locally selected `:ScoperDatabase` still takes priority over the configured
build path. Use `:ScoperDatabase!` to clear that selection. Export includes the
current selection, made root-relative when inside the project.

## Precedence and supported settings

Settings merge in the following order. Later values win.

1. Scoper's built-in defaults.
2. Optional `settings` in Scoper's [user config.json](https://github.com/abhi-k9/scoper-lua/blob/a029428cc0ef303f87e7f529a15985d4f9b9da51/docs/interface.md#state-migration).
3. Host `setup()` options, including this configuration's `local.lua` or `local.json`.
4. Project `.scoper.json` settings.
5. Optional `overrides` in Scoper's user `config.json`.
6. Trusted `project_config.overrides` supplied through the host.

Dictionaries merge. Arrays replace previous values, even when empty.
`default_excludes` supplies the initial rules for new scopes. An explicit
`exclude` list on a scope replaces those rules.
Omitted scope includes default to empty. Without `active`, a new project's
`default` scope wins if present, otherwise the first sorted name.

Allowed JSON settings are:

- `default_excludes`: array of glob strings.
- `picker`: `auto`, `fzf`, or `telescope`. A manual `g:scoper_picker` override wins. This config ships Telescope. The `fzf` preference requires a separate fzf-lua installation and otherwise falls back to Telescope.
- `compilation_database`: `path` (string or `false`) and `candidates` (array,
  maximum 256). Existing database resolution rules still apply.
- `lsp`: `mode` (`disabled`, `native`, `selected`, `filtered`), `startup`
  (`fallback`, `prepare`), `watch` (boolean), and four timing settings in
  integer milliseconds (1–600000): `debounce_ms`, `prepare_timeout_ms`,
  `shutdown_timeout_ms` and `exit_timeout_ms`. The last two control the
  graceful shutdown period and additional wait for clangd to exit.

Executables, arbitrary clangd arguments, `query_drivers`, root resolvers and Lua
callbacks belong in trusted local setup, and are rejected in project JSON.
Export omits those machine-specific values. An existing local database resolver
still has its normal precedence over a configured path.

To ignore project files entirely, set `scoper.project_config.enabled = false`
in your host settings. To enforce a personal preference while retaining project
settings, use, for example, `scoper.project_config.overrides.picker = "telescope"`.
`setup()` replaces the local base options; `patch()` updates that base without
copying a project's settings into the next root's configuration.

## Failure handling

Files are limited to 1 MiB and must be regular files, not symlinks. Unknown
fields, arrays in place of objects (including empty arrays), invalid types/globs and unsupported versions reject the whole document.
Reads compare file identity, size and modification metadata before and after
reading. If a concurrent edit or replacement is detected, reload is rejected;
finish saving the file and run `:ScoperConfigReload` again.
Explicit reload leaves the working configuration intact on validation failure;
setup/root changes use that root's last valid document in this editor, or host
defaults if none exists. Saved scope data is not deleted. Inspect file status
with `:lua vim.print(require('scoper').project_config_status)`.

Exports publish complete JSON from a temporary file in the same directory.
Non-overwriting export uses a hard link for race-safe creation; on filesystems
without hard-link support it reports an error. Explicit `Export!` uses atomic
rename and is last-writer-wins. Both clean up temporary files after reported
failures. No automatic migration or background rewriting is performed.

The lifecycle, precedence, validation and export regression tests run in temporary
roots. Native Windows filesystem behavior still requires platform verification.
