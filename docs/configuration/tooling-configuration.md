# Language tools and executable policies

[Choose tools](#selection-and-merge-rules) · [TOML](#toml-with-tombi) ·
[Python](#python-provider-coordination) · [Inspect formatting](#inspect-formatting-for-this-file) ·
[Format on save](#opt-into-format-on-save) · [Compilers](#compiler-and-runtime-discovery) ·
[Node.js](#nodejs-requirements) · [Missing tools](#reading-the-mason-health-report)

Choose the tools this machine should install in [`local.lua`](customization.md).
Use these three lists together.

- `tools.servers` chooses language servers by their Neovim names.
- `tools.packages` chooses other Mason packages, including formatters and
  debug adapters.
- `tools.parsers` chooses Tree-sitter parsers for syntax highlighting and
  syntax-aware editing.

**Each list replaces its defaults.** The example below narrows the installation
to a few languages. Keep only the settings you want to change. Choosing a
formatter in `tools.formatters` also requires its executable to be installed.

```lua
return {
  tools = {
    servers = { "lua_ls", "pyright", "ruff", "jsonls" },
    packages = { "stylua", "debugpy", { "prettierd", version = "0.29.0" } },
    parsers = { "lua", "python", "json", "markdown", "markdown_inline" },
    parsers_on_demand = false,
    formatters = {
      lua = { "stylua" },
      python = { "ruff_format" },
      c = {}, -- Remove clang_format. The unlisted-filetype policy can still run.
    },
  },
  lsp = {
    servers = {
      clangd = false,
      lua_ls = { settings = { Lua = { diagnostics = { globals = { "vim", "describe", "it" } } } } },
    },
    python = { organize_imports = "ruff", type_checking = "basic" },
  },
}
```

## Selection and merge rules

| Setting | Default | Meaning |
| --- | --- | --- |
| `tools.servers` | Existing `mason-lspconfig.nvim` list in `lua/plugins/mason.lua` | Replace the requested installation list, using lspconfig server names. `name@version` preserves a Mason server pin. |
| `tools.packages` | Existing `mason-tool-installer.nvim` list in `lua/plugins/mason.lua` | Replace the requested non-server Mason package list. Strings or Mason installer entries are accepted. A pin may use `name@version` or `{ "name", version = "version" }`. |
| `tools.parsers` | Existing parser list in `lua/plugins/treesitter.lua` | Replace startup parser requirements. An empty list disables this config's automatic parser builds, including first use and update hooks. Installed/bundled parsers can still highlight. |
| `tools.parsers_on_demand` | `true` | With a nonempty parser list, also install supported parsers when opening additional languages. Set `false` to keep automatic provisioning to the startup list. |
| `tools.formatters` | No overrides | Merge filetype keys into Conform defaults; each filetype value replaces its formatter list/options. `{}` clears that list and allows the unlisted-filetype fallback. |
| `tools.development` | Whether LuaLS or StyLua is selected | Include optional `luacheck`/StyLua development checks in health reporting. |
| `lsp.servers` | No overrides | Apply server configuration tables after shipped defaults and before the first automatic activation. A value of `false` suppresses installation from the server list and Mason automatic enable for that server. |

### Install, enable or remove a server

| Goal | What to change |
| --- | --- |
| Keep the shipped list | Omit the key. |
| Extend the list | Copy the shipped entries and add your own, or extend them with a Lazy `opts` function. |
| Stop requesting installation | Remove the server from `tools.servers`. Previously installed servers can still start. |
| Stop automatic installation and activation | Set `lsp.servers.NAME = false`. The installed package stays on disk. |
| Control activation separately | Override `mason-lspconfig.nvim`'s `automatic_enable` with `false`, an allowlist or an `exclude` list. |
| Uninstall a package | Review the cleanup preview below or use Mason's own uninstall action. |

Lazy merges plugin options before the installers check prerequisites.
Use Lazy specs for completion providers, schemas and Lua libraries.
Lazydev loads libraries only when a Lua buffer refers to them.

### Conditions, version pins and offline installs

Entries in `tools.packages` may use `condition = false` or a function returning
a boolean. Return `false` to opt out. A missing return value is a configuration
error because it could silently drop a required tool from an offline seed.
Server entries in `tools.servers` are name/version strings. Disable their
installation and automatic activation with `lsp.servers.NAME = false`.
An explicit opt-out applies to installation, health checks and offline seed
validation. Missing installation prerequisites can block an automatic install.
A working installation can still run without a downloader. A missing runtime
such as Node affects already installed servers too.

If two enabled entries request different versions of the same package,
setup reports an error before either installer runs. This check includes
server aliases and requirements added by Lazy `opts` functions. Disabled
entries do not count. For `tools.packages`, use either an exact pin or a
`version_range`. A plain duplicate keeps the range. Two different enabled
ranges conflict. The installer resolves ranges, so a range cannot establish
the Node requirement of a specific release. Use an exact pin if the offline
seed must contain a specific version.

An empty package directory can look installed to Mason, so both the seed
check and `:checkhealth config` inspect the install receipt and verify the
recorded binaries and links. A package that declares executables needs
launcher records. Each recorded launcher must be executable and its target
readable. A working copy elsewhere on PATH cannot repair a broken seed.
For an incomplete package, reinstall with `:MasonInstall --force NAME`
(include `@VERSION` for a pin), then repeat the check.

Each Mason installer checks its own final options against the other
installer's declarations. Tree-sitter parser options are independent. Use
`:checkhealth config` to inspect all three lists together.

Server/package aliases use metadata from an already loaded Mason-LSP bridge or
Mason registry, with the shipped server aliases as a fallback. Resolving intent
does not load the bridge or download registry metadata. Custom aliases therefore
need local registry metadata to be available for package identity, health and
cross-installer pin validation. The host knows the default prerequisites
even with an empty registry. A local `pkg:npm/` source also identifies a
custom npm package for health and pending tool installation checks.

Use `:MasonToolsInstall` for missing tools or `:MasonToolsUpdate` to also
update eligible unpinned tools. The installer evaluates package eligibility
before refreshing the registry. It checks installation prerequisites only
after version resolution identifies pending work. A current installation
needs no Node or Python installer probe, including for unpinned tools. See the
[Python checks and upgrade behavior](#python-installation-checks).

### Preview cleanup before removing packages

Run `:MasonToolsClean --dry-run` and review the names in
`:messages`. Run `:MasonToolsClean` only if you want to uninstall all the
listed packages. Declared servers stay protected even when disabled.
`mason-lspconfig` still owns their installation. Manually installed packages
outside both lists can appear in the preview. To retain one without installing
it automatically, include `{ "package-name", condition = false }` in your
existing `tools.packages` list. An empty list for both servers and tools
leaves every registered global package eligible for removal.

Selecting a language does not infer every formatter, debugger or parser.
Keep the three lists coherent. Ruff's server and Conform formatters share one
binary. The shipped defaults install `ruff` only through the server list to
avoid concurrent installers. If disabling its server but retaining formatting,
request `ruff` in `tools.packages` instead.

### Refresh Tree-sitter parsers

Online, the Tree-sitter plugin’s build hook runs `:TSUpdate` when
[automatic builds](#selection-and-merge-rules) are enabled and the
[prerequisites](../getting-started/setup-reference.md#for-automatic-parser-builds)
are available. If you manage parsers manually or the tools were missing,
run `:TSUpdate` after restoring the plugins and fixing prerequisites.
Wait for builds to finish and restart Neovim. For a missing parser use
`:TSInstall LANG`. For offline use, rebuild the [kit or seed](../workflows/offline-install.md)
on a connected machine and transfer it to the destination.

Function, class and argument motions
do nothing in buffers without a parser, including plain text. Try the
motion again after the parser loads or you set the correct filetype.

Neovim 0.13.0 bundles an older Vimscript parser. Highlighting and folds
still work with it. If the context or text object queries need the newer
grammar, Neovim shows a warning once and skips the affected features,
including motions such as `]f`. With the [build tools](../getting-started/setup-reference.md#for-automatic-parser-builds)
available, run `:TSInstall! vim` and restart. Offline, use a
[matching seed](../workflows/offline-seed.md) that includes the Vim parser.

With automatic builds enabled, a failed on-demand parser build can retry
when you open another buffer for that language after five minutes. A
missing tool can be detected as soon as it is on PATH. To retry manually,
run `:TSInstall LANG`.

Set `globals = { treesitter_auto_install = false }` to skip parser build
prerequisites and offline parser requirements even with a nonempty list.
With automatic builds enabled, an offline seed still needs the selected
parsers even if the machine lacks a compiler or download tools.

## TOML with Tombi

Mason installs `tombi` once through `tools.servers`. The same executable
provides TOML diagnostics, completion and formatting. Open a TOML file and
check `:WorkspaceInfo` for the server and `:FormatInfo` for the formatter.
Use `<leader>cf` to format. Formatting on save stays opt-in.

Tombi looks for `.tombi.toml`, `tombi.toml`, `.config/tombi.toml` or
`[tool.tombi]` in `pyproject.toml`, starting in the file's directory.
Both the server and Conform use local and cached schemas. This keeps
downloads out of the save path and avoids a Tombi 1.12 issue where the
server can miss edits during its initial catalog download. For a project
schema, use a local directive such as `#:schema ./schema.json` at the top of
the TOML file. To cache a trusted remote schema, run `tombi lint file.toml`
once while online, then reopen Neovim. With Mason's executable on Neovim's
PATH, `:!tombi lint %:p:S` does this for the current file on disk.

### Upgrading from Taplo

1. [ ] The default profile requests Tombi automatically. If you maintain a custom
   `tools.servers` list, replace `"taplo"` with `"tombi"`. Remove old Taplo
   entries from `tools.packages`, `tools.formatters.toml` and `lsp.servers`.
2. [ ] Tombi ignores `.taplo.toml` and `taplo.toml`. Port any project rules to
   [Tombi's configuration](https://tombi-toml.github.io/tombi/docs/configuration/)
   and review the first format diff.
3. [ ] If needed, run `:MasonInstall tombi` online and restart Neovim. Verify
   Tombi in `:WorkspaceInfo` and `:FormatInfo` with a TOML file open.
4. [ ] Run `:MasonUninstall taplo` to remove an old Mason installation if
   nothing else uses it. Confirm `:Mason` still lists Tombi as installed
   if you use its package. Refresh full offline kits after cleanup.

The default Mason configuration blocks automatic activation of leftover
Taplo installations, even if you request no server installs. Upgrading
does not delete packages or project files.

## Python provider coordination

`lsp.python.ruff_hover` defaults to `false` when Pyright is selected and `true`
otherwise. `organize_imports` accepts `"ruff"`, `"pyright"` or `"none"`; its
default is Ruff when selected, then Pyright, then none. Pyright's import action
and Conform's Ruff import action follow that choice. `type_checking` accepts
`"basic"` (default), `"strict"` or `"off"`.

This retains hover/import functionality for a Ruff-only or Pyright-only stack.
Explicit `lsp.servers.pyright = false`/`ruff = false` also informs coordination.
If manually enabling providers outside these installation lists, set the policy
explicitly. Python formatting still requests `ruff_format` by default; replace
`tools.formatters.python` when using another formatter or no Ruff binary.

Ruff discovers `pyproject.toml`, `ruff.toml` or `.ruff.toml` without an
editor override. Keep shared lint and format rules in the project. For an
[editor setting](https://docs.astral.sh/ruff/editors/settings/) such as
checking import order, merge this entry into `lsp.servers` in `local.lua`.

```lua
ruff = { init_options = { settings = { lint = { extendSelect = { "I" } } } } },
```

If you have no editor settings, omit the override. An empty Lua table
(`settings = {}`) can reach Ruff as a JSON list (`[]`), which it rejects.
Restart Neovim after changing local settings.

## clangd logging and position encoding

The default command is `clangd --log=error`. Neovim records server stderr
as errors, even for routine indexing messages. This flag keeps clangd
errors in `:log lsp`. Compiler diagnostics still arrive over LSP. It has
no effect on background indexing, completion or other servers.

For one reproduction, use **one** log setting. If you use the defaults,
merge this entry into `lsp.servers` in your personal `local.lua`.
Keep any other server settings. If you use `local.json`, add the equivalent
`"clangd": { "cmd": ["clangd", "--log=verbose"] }` there. Creating
`local.lua` would cause the editor to skip your JSON settings.

```lua
clangd = { cmd = { "clangd", "--log=verbose" } },
```

A custom command replaces the default. Preserve your executable and
other arguments if you already set `cmd`. Check for a
[Scoper command override](../scoper/scoper-integration-notes.md#configure-the-integration),
a log level in `clangd_args` or `extra_args`, or `CLANGD_FLAGS` in the
environment or `lsp.servers.clangd.cmd_env`. Change the existing source
of the flag in that case.

1. Restart Neovim to load personal settings. Open the affected source file
   and confirm clangd is attached with `:checkhealth vim.lsp`.
2. Open `:log lsp` and search the latest session for the filename and
   `ASTWorker building file`. Check the working directory and command there.
   For a header, look for `inferred from` and the source path. A line about
   loading a database alone tells you nothing about which entry won.
3. Restore your previous setting and restart. Keep the log private. It can
   contain source text, paths and credentials. Neovim's own
   [RPC log level](../workflows/troubleshooting.md#preemptive-verbose-logging)
   controls client tracing separately.

Neovim offers `general.positionEncodings` and reads the server's
`positionEncoding` reply. The default clangd initialization hook drops
nvim-lspconfig's deprecated `offsetEncoding` extension. To check the
negotiated value in a C++ buffer, run
`:lua =vim.lsp.get_clients({bufnr=0, name="clangd"})[1].offset_encoding`.
A custom `before_init` replaces the hook.

## Inspect build flags

Use `<leader>ci` or `:ClangCompileInfo` to [inspect the recorded commands](../scoper/scoper-integration-notes.md#inspect-compilation-commands)
for this file. Use `<leader>cI` to enter another path. Both read the selected
database without building, running clang-tidy or changing clangd. Keep
compiler definitions private.

To see what clangd **used**, compare the record with a
[short clangd trace](#clangd-logging-and-position-encoding). For example,
a saved command can say `-std=c++17` while the [project template](../templates/cpp/README.md)
appends `-std=c++20` for the same file. The last standard flag wins in
clangd. Your build and the saved record stay unchanged.

## Header and symbol shortcuts

For C, C++, Objective-C, Objective-C++ and CUDA files with clangd attached,
`<leader>ch` opens clangd's corresponding header or source in this window.
Ctrl-o returns to the original file, including unsaved edits.
`<leader>lS` shows the symbol name and its enclosing container when present.
These Normal-mode actions require a matching file or symbol. Starting
either action again cancels the previous pending request on its original
client. Stay in the same window at the same position while waiting.
After an edit, rename, move or server reattachment, repeat the action.
Check `:checkhealth vim.lsp` if the keys are absent.

In Normal mode, `<leader>la` asks each code action provider about the cursor.
If the live providers reply without errors and offer no enabled action, it
tries the whole nonempty line once. Use `V` then `<leader>la` to request the
line directly. Cancelling the menu ends the request. If a provider detaches,
its old actions expire even if it immediately reattaches. Reopen the menu
to get fresh actions.

## External Clang files per project

Use these commands when a team keeps style and analysis rules outside the
source tree. Check the active Scoper root with `:WorkspaceInfo` first.
Choose either file or both. The build selection is independent.

```vim
:ScoperDatabase ../build/debug/compile_commands.json
:ClangFormatFile ../team/.clang-format
:ClangTidyFile ../team/.clang-tidy
```

Use a readable file. Relative paths start at the active project root.
Absolute paths and `~/` also work. For example, on Windows use
`:ClangFormatFile C:/Team Rules/.clang-format` without quotes. Use Tab
for file completion. Run either file command with no argument to show
the root and current choice. The selection applies on the next invocation,
survives restarts and follows the project across scope and build changes.

- **Format** with `<leader>cf` in Normal or Visual mode. Conform passes
  `--style=file:<path>` to clang-format, including on an opted-in save.
  `:FormatInfo` shows the selection separately from nearby candidates.
  Check that clang-format is available. Direct LSP formatting (`<leader>lf`)
  and the LSP fallback use clangd's own style discovery.
- **Check** a saved C or C++ file with `:ClangTidy`. Install standalone
  `clang-tidy` on PATH and use trusted builds and rules. The command runs
  asynchronously and passes `--config-file=<path>` when you selected rules.
  It applies no fixes. Use `:lopen` in the original window, then `:lnext`
  and `:lprevious`. A new check supersedes the previous one in that window.
  If you edit the file, switch projects or change that window's location
  list while the check runs, Neovim discards the late results. Save and
  rerun `:ClangTidy` when ready.
- **Build flags** come from the original database selected with
  `:ScoperDatabase` or resolved by Scoper, even when clangd uses a
  filtered copy. The `-p` option needs a directory containing a file named
  `compile_commands.json`. Choose a standard filename for this command.
  Without a resolved build, clang-tidy uses its own discovery.

The editor checks that the source resolves inside the active project.
A new file can inherit the project style if its parent directory already
exists there. A dangling symlink or a link out of the project cannot.
Check `:FormatInfo` in the source buffer if the style is missing.

The external choices leave
the source tree, build files and live clangd diagnostics alone. For shared
rules that clangd should also see, use [project dotfiles](../templates/cpp/README.md).
If a selected file moves, select it again or clear that choice to resume
normal discovery. Clearing never deletes the external files.

```vim
:ClangFormatFile!
:ClangTidyFile!
```

## Inspect formatting for this file

Run **`:FormatInfo`** in the source window, even with unsaved changes.
Search with `/`, refresh with `r` and close with `q` or Escape. Refresh follows
the original split and buffer. If you replace the buffer or close that split,
run the command again in the desired file. Inspection sends no formatting
request and never writes the file.

| Question | Where to look |
| --- | --- |
| Will saving run Conform? | Check **On save**, eligibility and both pause flags. A custom Conform hook controls its own timing and pauses. |
| What will `<leader>cf` do in Normal mode? | Check the ordered list and LSP policy. In Visual mode the selection can require range support. |
| Can I request only LSP formatting? | **Direct LSP** lists whole-document candidates for `<leader>lf`. It requests edits from the attached formatters in sequence. |
| Why did whitespace change? | Check EditorConfig and **Separate host trim**. Each operates independently of the Conform pause flags. |

Before Conform loads, the preview uses declared settings and checks executables
on PATH. Lazy overrides can change these settings. A local Prettier install
can win even when PATH has no executable. After Conform loads, **Plan** uses
its whole-buffer selection API for supported static configurations. Dynamic
selectors, conditions and custom LSP filters can make the result indeterminate.
Use `:ConformInfo` or `<leader>cF` to load Conform explicitly and see its runtime
diagnostics. Conform's own inspection can evaluate user hooks.

- JavaScript and Markdown use the first available choice, `prettierd` then
  `prettier`. Both need Node. Python can run Ruff formatting followed by
  import organization. A fallback server is used when no tool is available.
- For an unlisted filetype, Conform prefers LSP and otherwise runs its own
  `trim_whitespace`. Clearing a filetype list with `{}` permits this fallback.
  This can still trim a file when the separate host trim is disabled.
- Nearby formatter files are **candidates**. Finding `package.json` or
  `pyproject.toml` alone says nothing about its contents. Each tool decides
  what to read. For shell files the shipped shfmt policy omits `-ci` when
  it finds an ancestor `.editorconfig`.
- The format-on-save switch follows the current project. Formatter lists are
  part of plugin configuration. Restart in the intended project after changing
  those lists. Use `:WorkspaceInfo` to inspect active clients and directories.

## Opt into format-on-save

Formatting on save is off by default. To enable it, merge the following
setting into `local.json` and restart Neovim.

```json
{ "editing": { "format_on_save": true } }
```

If you use `local.lua`, it takes precedence. Add `editing = { format_on_save = true }`
to the returned table there. The setting follows the active project at write
time. The first eligible save loads Conform and waits up to 500 ms for
formatting. The hook skips read-only, nonmodifiable, binary, virtual, special,
diff-filetype and large-file buffers. Try `:ConformInfo` to check the formatter for your file.

- `:FormatToggle` pauses or resumes formatting in the current buffer.
- `:FormatToggle!` changes the global pause. Both pauses must be clear.
  The commands report the pause state and leave your opt-in setting unchanged.

[Trailing-whitespace cleanup](editing-ui-configuration.md#content-and-navigation)
runs independently. EditorConfig can also request trimming.

### Check a formatted save

Use a small, disposable source file in the project. Choose a language
with a formatter you have installed.

- [ ] Run `:FormatInfo`. Check **On save**, eligibility and the two pause
  flags. The selected formatter or LSP client should be available. If the
  plan is uncertain, check `:ConformInfo` after the first save.
- [ ] Change spacing **inside** a statement in a way your formatter normally
  corrects. Save with `:w`. Expect the spacing to match the project style.
  Trimming trailing spaces alone cannot confirm formatting ran.
- [ ] Reopen the file. Confirm the formatting reached disk. If it didn’t,
  check `:messages` and [inspect the plan](#inspect-formatting-for-this-file)
  from that file. Custom or [asynchronous hooks](#asynchronous-lsp-formatting)
  can have different timing.

### Custom save callbacks

For a different timeout or your own policy, use a Lazy override in `local.lua`.
An explicit Conform `format_on_save` or `format_after_save` option takes
precedence, so the built-in hook skips that write. Include the loading event
and check both flags in your callback if you want the pause commands to work.

```lua
return {
  plugins = {
    {
      "stevearc/conform.nvim",
      event = "BufWritePre", -- load before the first save
      opts = {
        format_on_save = function(bufnr)
          if vim.g.disable_autoformat or vim.b[bufnr].disable_autoformat then return end
          return { timeout_ms = 500 }
        end,
      },
    },
  },
}
```

The example retains the configured formatters and LSP fallback. Change
`timeout_ms` to adjust the wait for synchronous formatting.

## Asynchronous LSP formatting

`<leader>lf` requests whole-buffer formatting from attached LSP servers. It
does not invoke a separate CLI formatter; use `<leader>cf` for Conform's
configured formatter selection and LSP fallback. The Conform mapping waits for
formatting to finish or time out before returning to editing. Use `v` or `V`
for a range where supported. A Ctrl-v block stays selected and unchanged.

The LSP-only action asks one server at a time. It drops late edits if the
text changed and skips a server that withdrew formatting support. Saving
or running `<leader>cf` cancels the pending request for that buffer before
Conform starts, so an old reply cannot change the text during formatting.

Renaming, unloading or deleting the buffer, detaching the current formatter,
repeating `<leader>lf` or reaching the five-second timeout also cancels the
request. The server may still finish its work. Neovim ignores that reply.
To retry, run `<leader>lf` again and wait before editing or saving.

Neovim can run an `LspRequest` autocommand before returning the new request ID.
The wrapper also cancels that ID if the hook already invalidated or superseded
the operation, preserving any newer request. The behavior is checked against
[Neovim's client request implementation](https://github.com/neovim/neovim/blob/v0.13.0/runtime/lua/vim/lsp/client.lua#L805).

## Compiler and runtime discovery

```lua
return {
  tools = {
    executables = {
      compiler = "/opt/LLVM/bin/clang", -- Windows: [[C:\Program Files\LLVM\bin\clang.exe]]
      vswhere = [[D:\Visual Studio\Installer\vswhere.exe]],
      python = "/opt/python/bin/python3", -- optional health runtime probe
    },
    native_sorter_build = false, -- always retain Telescope's Lua sorter
  },
}
```

Enter a program name or path in `tools.executables`. Leave out shell flags. An explicit compiler wins over inherited `CC`, then normal compiler
discovery applies. The selected compiler is exposed through `CC` to tree-sitter.
Global project directory changes reconcile `CC` immediately: leaving a project
compiler restores the inherited value, preserving intervening external edits.
Window/tab directory changes do not change this process-wide environment.
An empty project `tools.executables = {}` also clears a machine compiler override.
For the native Telescope sorter, an explicit compiler uses CMake with literal
`-DCMAKE_C_COMPILER=...` argv when CMake is present, including paths with spaces.
On Unix, a compiler without spaces can also use the Makefile's `CC` interface.
Paths containing shell/Make/CMake metacharacters (such as `$`, `;`, `&` or `%`)
skip this optional native build and retain the Lua sorter: these backends generate
command text after the initial process launch. The compiler remains available to
tools with a literal executable-path interface. An explicit trusted build override
can provide a different supported backend.
Windows Make is selected automatically only for its own `gcc` default: that
Makefile overrides environment `CC`. CMake/MSVC remains the fallback. Existing
CMake build-directory caches retain CMake's own compiler rules; rebuild or clear
that plugin's build directory when switching toolchains.

`tools.native_sorter_build` may also be a Lazy build command string or build
function; explicit overrides are trusted and bypass automatic prerequisite
selection. Missing supported build tools select the Lua sorter quietly.
`tools.executables.vswhere` changes this config's bounded MSVC discovery probe;
tree-sitter/CMake retain their own Visual Studio discovery behavior. For a
nonstandard installation their native environment/toolchain setup is still
required. No third-party discovery implementation is patched.

### Node.js requirements

Use **Node.js 24 LTS** with npm for the default selection. Each release
sets its own support policy. These are the minimums declared in the
published npm packages for the reviewed Mason releases. A different
release needs [fresh evidence](../development/plugin-updates.md#verify-node-requirements).

| Mason package | npm release | Node.js minimum |
| --- | --- | --- |
| `pyright` | `pyright@1.1.414` | 14 |
| `bash-language-server` | `bash-language-server@5.8.1` | 20 |
| `prettierd` | `@fsouza/prettierd@0.29.0` | 22 |
| `yaml-language-server` | `yaml-language-server@2.0.0` | 22.13.0 |
| `typescript-language-server` | `typescript-language-server@6.1.0` | 22.22.2 |

`html-lsp`, `css-lsp` and `json-lsp` use `vscode-langservers-extracted@4.10.0`,
which declares no Node engine. The Bash debugger ships as a VSIX and
uses Node without npm. Its extension manifest lists `^12.18.3`, which the
host treats as advisory. All three servers and the Bash adapter completed
initialization on Linux with Node 24.22.3. That check covers startup only
and establishes no minimum version.

Run `:checkhealth config` and find **Language runtimes**. It checks Node
once per report, separates installed requirements from proposed updates
and reports missing npm separately. Only npm installs and updates need
npm. A working command may still be outside its declared support range.

Read the Mason row before acting. **Before installing** applies to the
selected target. **Before updating** means you can keep a compatible
installed release. **Installed release requires** means the current
command itself needs a different Node version. Check the actual executable
if your project supplies its own command.

- For `tools.packages` the installer skips pending work when the resolved
  Node version is below a verified minimum. A skip completes normally and
  keeps the package selected. Switch Node in your launch shell, restart
  Neovim and retry `:MasonToolsInstall` or `:MasonToolsUpdate`.
- A pin uses its own release. Unknown releases, ranges and unrecognized
  version output leave installation to Mason. Direct `:MasonInstall`
  requests use Mason's own checks.
- The server installer checks executable availability before refreshing
  the registry. Server version advice leaves activation unchanged. Project
  TypeScript, local Prettier and custom commands can differ from Mason.
  `:FormatInfo` and `:WorkspaceInfo` inspect availability without starting
  Node. Check the project's own `package.json` and selected executable.

### Python installation checks

`tools.executables.python` chooses an additional runtime health probe. Mason's
PyPI installer independently resolves canonical `python`/`python3` names on PATH;
an arbitrary custom interpreter path does not override that interface. The
installer readiness gate checks the same PATH candidates and venv/ensurepip
with a bounded subprocess. Use `condition` to select packages and
`install_condition(name)` for extra readiness checks on pending work. Both
the custom readiness check and the host checks must pass. Keep those
callbacks read-only. Health evaluates selection and checks pending installs,
including custom readiness gates. An up-to-date PyPI installation needs no
installer interpreter probe.
Until `:Lazy restore mason-tool-installer.nvim` and a restart, an older
checkout checks prerequisites earlier and may still launch Python.

A working Store-installed Python is accepted; the
uninstalled App Installer shortcut fails the probe without opening the Store.
Add the intended Python installation to PATH
for Mason; use `debug.python` for the debugger's literal custom interpreter.
The health report names a failed custom probe separately from the PATH check.

## Reading the Mason health report

Run `:checkhealth config` and search for the package name. For example,
`lua_ls` appears as `lua-language-server`. Each selected package has one
entry, even when both installation lists mention it. The check reads local
metadata and receipts. It leaves the registry, packages and installer queue
alone. A first report can precede the automatic installation of a server.

| Report | What to do |
| --- | --- |
| Installed, receipt and launchers checked | The recorded links and targets exist, the launchers are executable and the requested pin matches. Test attachment with `:checkhealth vim.lsp` in the relevant file. |
| External executable on PATH | Check the reported path. A system tool can work for clients that search PATH. Some adapters use Mason paths directly. The external command cannot satisfy a Mason version pin or an offline seed requirement. |
| Missing | If selected intentionally, use the suggested `:MasonInstall NAME` when online. Include the displayed `@VERSION` for a pin. |
| Incomplete or incorrect version | Inspect `:MasonLog`. Repair the named package with `:MasonInstall --force NAME`, preserving any pin. |
| Intentionally disabled | Review `condition` or `lsp.servers.NAME = false` only if you wanted the tool. This does not remove existing packages. |
| Install blocked | Fix the listed prerequisites or review your `install_condition`. Restart after changing PATH and check again. |
| Installing in this editor | Wait for the live Mason job to finish. Another editor's progress cannot be inferred from a leftover directory. |
| Unknown alias, unavailable registry or unverified receipt | Verify the spelling and registry. Run `:MasonUpdate` on a connected machine and check again. Avoid reinstalling an unidentified package. |

The report checks files and known runtime prerequisites without starting
language servers or debugger sessions. A package with no declared launcher
gets an informational entry. For offline machines, [check the seed](../workflows/offline-seed.md#build-a-manual-seed-online)
on the build host. See [troubleshooting](../workflows/troubleshooting.md#a-selected-tool-is-missing)
for shell checks.

## Missing tools, inspection and verification

| Question | Command |
| --- | --- |
| Did I disable this tool or is a prerequisite missing? | `:checkhealth config` |
| Is the package installed? | `:Mason` or `:checkhealth mason` |
| Which installation lists did Lazy resolve? | `:lua vim.print(require("config.tool_intent").resolved())` |
| Which automatic actions were skipped? | `:lua vim.print(require("config.tooling").skipped())` |
| How can I see an install error directly? | Run `:MasonInstall NAME` or `:TSInstall LANG` manually. |

The offline check in [`scripts/offline-seed-check.lua`](../../scripts/offline-seed-check.lua)
reads the requested lists before checking prerequisites. It shares package
identities, versions and conditions with startup and the health report.
This lets you prepare a seed on a machine that lacks a build tool.

Targeted regressions cover pins, disabled conditions, unavailable requested
packages, seed version mismatches, list replacement, empty parser opt-out,
provider combinations, literal compiler argv and first-client configuration.
Run `make test` and `make test-seed` from the documented test environment.

Relevant upstream contracts:

- [Mason automatic enable and server installation](https://github.com/mason-org/mason-lspconfig.nvim#configuration)
- [Mason tool installer conditions and versions](https://github.com/abhi-k9/mason-tool-installer.nvim#configuration)
- [Mason's Python discovery](https://github.com/mason-org/mason.nvim/blob/2a6940af80375532e5e9e7c1f2fc6319a1b7a69d/lua/mason-core/installer/managers/pypi.lua)
- [CMake compiler selection](https://cmake.org/cmake/help/latest/variable/CMAKE_LANG_COMPILER.html)
- [Telescope native sorter's Makefile](https://github.com/nvim-telescope/telescope-fzf-native.nvim/blob/b25b749b9db64d375d782094e2b9dce53ad53a40/Makefile)
- [Neovim LSP configuration](https://neovim.io/doc/user/lsp/#vim.lsp.config())
- [Lazy plugin specification and options](https://lazy.folke.io/spec)
