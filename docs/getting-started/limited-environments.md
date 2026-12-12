# Using the config without a full development environment

Neovim 0.13+ and Git are enough to obtain and run the plugin configuration.
No separate Lua, LuaRocks, or Rust installation is required. Plugin cloning still
needs network access, or a prepared offline seed. A Nerd Font affects glyphs,
not whether the editor works.
Set `ui.icons=false` in the ignored root `local.lua` for ASCII indicators.
See [customization](../configuration/customization.md) and [tool selection](../configuration/tooling-configuration.md)
to choose languages, explicit executables or deliberate provisioning opt-outs.

Terminal image previews are also off by default. `:ImageOpen path/to/image.png`
uses the system viewer unless you opt into rendering; missing renderers or
ImageMagick use the selected fallback. Set `images.fallback = "notify"` on a
headless/remote system to avoid opening an application. Details and platform
requirements are in the [image-preview guide](../configuration/image-previews.md).

Automatic tool installation remains enabled when prerequisites are available.
The config checks known prerequisites for the shipped package selections before
queuing installs or native builds. Custom packages retain their upstream
installer requirements. It records unsupported work for `:checkhealth config`
instead of generating a popup for every failed attempt.

| Missing prerequisite | Behavior |
| --- | --- |
| Node | Skip npm-based servers/formatters and the Bash debug adapter. Installed Node-based language servers are also excluded from automatic activation. |
| npm | Skip npm-based installation; an already-installed server can still run with Node. |
| Cargo or rustc | Skip rust-analyzer installation and automatic activation. Lua completion does not require Rust. |
| Python 3 with `venv` and `ensurepip` | Skip automatic installation of clang-format and debugpy. Uninstalled Windows Store shortcuts and partial Python installs fail the probe; working Store installations remain supported. Debian/Ubuntu may need `python3-venv`. |
| curl/wget, or Windows PowerShell | Skip Mason installs that cannot download packages. |
| unzip, tar, or gzip | Skip the configured Mason packages that need that archive format. Windows ZIP extraction uses PowerShell. |
| Treesitter CLI, C compiler, curl, or tar | Skip automatic parser installation/update. Existing parsers still work; other filetypes retain Vim's basic syntax highlighting. |
| Native Telescope build chain | Skip the native sorter build. Telescope's Lua sorter remains available; an existing native artifact can still load. |
| Blink download/checksum utility | Use the Lua fuzzy matcher quietly. With those utilities available, keep the normal prebuilt Rust matcher and its failure reporting. |

Ruff uses ZIP assets on Windows and tar archives on Linux/macOS. Its Windows
installation needs PowerShell for extraction, not tar. ShellCheck's current
Windows asset is still a tar archive, so that prerequisite remains distinct.

On Windows, parser compilation recognizes MSVC Build Tools through `vswhere`,
even when `cl.exe` is absent from PATH. Telescope's Windows Makefile specifically
needs GCC; CMake can use MSVC. The MSVC and Python probes have 1.5-second bounds
and cache their results within the editor process. Health-check version commands
also have a 1.5-second bound per command; a timeout or spawn failure keeps the
report running and shows an unknown version or unavailable runtime.

Windows app execution aliases can refer to working Python installations as well
as uninstalled Store shortcuts. Checks pass arguments to Python, which makes
the shortcut fail without opening the Store. Alias paths follow Windows' case
rules. Python debugging tries another PATH candidate when an alias is unusable;
an explicit `debug.python` still takes precedence. See the
[debugger guide](../configuration/debug-terminal-configuration.md) for interpreter selection.

## Reporting and recovery

Run `:checkhealth config` to see the **Optional tooling skipped on this machine**
section alongside the existing system-tool checks. Health checks still flag
missing prerequisites and invalid versions. These reports describe available
integrations; missing optional components do not mean basic editing is broken.

Installing tools after startup does not invalidate every cached probe or re-enable
every skipped LSP in the existing process. Install the relevant prerequisites,
then restart Neovim to restore automatic
installation/activation. `:Mason` and `:MasonInstall <package>` remain available
for explicit installation; `:TSInstall <language>` can be used directly too.
The explicit commands retain their normal errors when prerequisites are absent.
For a previously skipped Telescope native sorter, run
`:Lazy build telescope-fzf-native.nvim` after adding its build tools.

No global notification or diagnostic filter was added. Compiler failures,
network failures with download tools present, broken servers, formatter failures,
and errors from an explicitly requested feature remain visible. Missing ripgrep,
fzf, a debugger, or lazygit can still prevent the corresponding command from
working; the health report identifies those tools. This policy avoids predictable
automatic failures rather than promising that every external feature works
without its dependencies.

## Periodic reminder

The config prompts you to review `:checkhealth config` on first interactive use,
then every **30 days** by default. It checks the interval on startup and when
focus returns, including in an editor kept open for more than a month. The
prompt appears even when no startup prerequisite check recorded a missing tool,
so it does not imply that a full health review has passed.

Customize the interval in the root `local.lua`:

```lua
return { globals = { tooling_reminder_days = 7 } } -- weekly; default is 30
-- Use 0 to disable reminders.
```

The last reminder time is saved as `tooling-reminder` under `stdpath('state')`,
so restarting the editor does not reset the interval. Headless tests and scripts
do not notify or consume that timestamp. Concurrent starts use a short filesystem
lease; an interrupted lease is cleared after a minute and retried on the next
focus/start. Future-dated leases after a clock correction are also cleared.
A paused editor whose claim has been reclaimed cannot replace the newer
timestamp or send a duplicate reminder.
If state cannot be saved, the prompt explains that and still avoids
repeating within the current session.

## Verification

On Linux with Neovim 0.13.0, a headless launch with the locked plugins,
an empty Mason cache and only `git` and `sh` on PATH opened Lua, Rust, Python,
Markdown, C++ and JavaScript buffers without notifications or startup errors.

In the original check, a disposable Linux environment used Neovim 0.12.6 with only `git` and `sh` on
PATH, installed plugin sources, and isolated config/data/cache/state directories.
There was no Rust, Lua executable, LuaRocks, Node/npm, Python, C compiler,
Treesitter CLI, make, ripgrep, or fzf. Opening Lua, Rust, Python, Markdown, C++,
and JavaScript buffers before the change produced nine Mason installation
errors and Blink binary download/checksum warnings.

The same startup after the change produced **zero notifications and zero
messages**. A second environment with no cached Mason registry also started
quietly. Explicit health checks retained the skipped-install, runtime, parser,
sorter, and completion-fallback reasons.
These integration probes were headless; interactive use also gets the periodic
informational reminder described above.

Regression specs cover missing and complete toolsets, already-installed Node
servers without npm, Windows Store Python aliases, incomplete Python installs,
per-package installer conditions and version pins, native sorter fallback, compiler-free parser
startup/first use, MSVC discovery, and automatic-enable exclusions/allowlists.
Windows prerequisite behavior is tested at the executable/process API boundary;
the reduced-PATH integration runs were on Linux.

At introduction, `make ci` passed **534 tests** locally: 229 configuration, 261 portable Scoper,
and 44 Python tests. One additional Windows API test is skipped on Linux.
Lint, formatting, and documentation checks passed as well.
Reminder regressions cover default/custom cadence, restart
persistence, disabling, headless runs, corrupt/future state, interrupted or
concurrent/future-dated leases, write failures, and focus checks in long-running sessions.

Two further PTY-backed launches with an attached terminal UI verified the same
reduced toolset interactively: the first showed only the informational health
reminder, and the restart had no notifications or messages. The prerequisite
regressions also verify that Mason table entries retain versions and caller
conditions, and that version-pinned LSP entries receive the same prerequisite
checks as unversioned entries.

## Upstream implementation references

- [Mason package metadata and installer prerequisites](https://github.com/mason-org/mason-registry/tree/main/packages).
- [Ruff archive formats](https://github.com/mason-org/mason-registry/blob/main/packages/ruff/package.yaml) and [ShellCheck archive formats](https://github.com/mason-org/mason-registry/blob/main/packages/shellcheck/package.yaml).
- [Mason Python virtual-environment creation](https://github.com/mason-org/mason.nvim/blob/2a6940af80375532e5e9e7c1f2fc6319a1b7a69d/lua/mason-core/installer/managers/pypi.lua).
- [Microsoft's Python installation and Store-shortcut FAQ](https://github.com/MicrosoftDocs/windows-dev-docs/blob/docs/hub/dev-environment/python.md#why-does-running-pythonexe-open-the-microsoft-store).
- [Mason LSP version parsing](https://github.com/mason-org/mason-lspconfig.nvim/blob/761d376b5fbe6b21f659432ffadc1205c660176c/lua/mason-lspconfig/features/ensure_installed.lua).
- [Mason tool installer per-package conditions](https://github.com/WhoIsSethDaniel/mason-tool-installer.nvim/blob/443f1ef8b5e6bf47045cb2217b6f748a223cf7dc/lua/mason-tool-installer/init.lua).
- [Treesitter source download and compilation](https://github.com/nvim-treesitter/nvim-treesitter/blob/a7250f678e38943f12cd72c6d962ad564626c0aa/lua/nvim-treesitter/install.lua).
- [Blink native/Lua matcher choices](https://github.com/Saghen/blink.cmp/blob/78336bc89ee5365633bcf754d93df01678b5c08f/lua/blink/cmp/config/fuzzy.lua).
- [Telescope native sorter Makefile](https://github.com/nvim-telescope/telescope-fzf-native.nvim/blob/b25b749b9db64d375d782094e2b9dce53ad53a40/Makefile).
