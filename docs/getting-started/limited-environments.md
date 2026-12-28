# Using the config without a full development environment

For an online install, start with Neovim 0.13.0 or newer and Git.
Without network access, prepare an [offline kit](../workflows/offline-install.md)
or [a seed for your existing profile](../workflows/offline-seed.md)
on another machine. Neovim includes Lua. LuaRocks and Rust are optional.

If a feature is missing, run `:checkhealth config`, look up its
prerequisites below and restart after installing them. To choose fewer
languages or supply your own executables, see
[tool selection](../configuration/tooling-configuration.md).

If icons appear as boxes, set `ui.icons = false` in the
[local settings](../configuration/customization.md) beside `init.lua`.
This switches to ASCII indicators.

Terminal image previews are also off by default. `:ImageOpen path/to/image.png`
uses the system viewer unless you opt into rendering; missing renderers or
ImageMagick use the selected fallback. Set `images.fallback = "notify"` on a
headless/remote system to avoid opening an application. Details and platform
requirements are in the [image-preview guide](../configuration/image-previews.md).

The config checks prerequisites before attempting to install its default
tools. Each check applies to the affected features only. Custom packages
follow their own installer requirements.

| Missing prerequisite | Behavior |
| --- | --- |
| Node | Skip npm-based servers/formatters and the Bash debug adapter. Installed Node-based language servers are also excluded from automatic activation. |
| Compatible Node version | `:checkhealth config` distinguishes an installed release from a proposed update. The package installer skips a verified incompatible release. Server version warnings leave automatic activation alone. |
| npm | Skip npm installations and updates. Installed commands can still run with a compatible Node. |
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

1. Run `:checkhealth config`. Look up the package in the
   [Mason report](../configuration/tooling-configuration.md#reading-the-mason-health-report).
   Check **Optional tooling skipped on this machine** for other builds.
   If the report flags an invalid compiler or Python override, run
   `:ConfigValidate`. Set the executable to a single command name or path
   in your personal settings, or remove the override and restart.
2. Install the prerequisites for the features you need. Restart Neovim so
   it checks your environment again and can enable the affected servers.
3. Inspect packages in `:Mason`. To retry an install, use
   `:MasonInstall <package>` for a tool, `:TSInstall <language>` for a parser
   or `:Lazy build telescope-fzf-native.nvim` for Telescope's native sorter.

Explicit commands still report failures. For example, a download can fail
even if curl is installed. Check `:MasonLog` for installer errors or
`:messages` for a build failure.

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

Neovim records the reminder in `stdpath('state')/tooling-reminder`.
Closing and reopening the editor preserves the interval. Headless tests and
scripts leave it alone. If two editors start together, a short-lived file
lock prevents duplicate reminders. Neovim retries an interrupted lock after
a minute on the next focus or startup. If the timestamp cannot be saved,
the prompt explains why and appears only once in that session.

## Verification

After a restart, open a small file in the language you care about.

- [ ] Run `:checkhealth config`. Check that the remaining missing tools
  are ones you chose to skip. For a required tool, [check the reason](../workflows/troubleshooting.md#a-selected-tool-is-missing).
- [ ] If you use a language server, run `:checkhealth vim.lsp` in the file.
  Check the client name and try `gd` on a known reference. It should open
  the definition. Ctrl-o takes you back.
- [ ] If you installed a parser, run `:InspectTree`. Expect a tree for
  the current file. Highlighting alone may come from another source.

For contributors, start with [the test instructions](../development/testing.md#testing).
These files exercise the checks without changing your installed tools.

| What changed | Where to look |
| --- | --- |
| Missing runtimes, Python aliases, MSVC discovery or native builds | `tests/tooling_spec.lua` |
| Package selection, version pins or installer conditions | `tests/tool_intent_spec.lua` and `tests/mason_installer_spec.lua` |
| Reporting missing tools | `tests/health_tool_intent_spec.lua` |
| Reminder timing, interrupted writes or concurrent starts | `tests/health_reminder_spec.lua` |

## Upstream implementation references

- [Mason package metadata and installer prerequisites](https://github.com/mason-org/mason-registry/tree/main/packages).
- [Ruff archive formats](https://github.com/mason-org/mason-registry/blob/main/packages/ruff/package.yaml) and [ShellCheck archive formats](https://github.com/mason-org/mason-registry/blob/main/packages/shellcheck/package.yaml).
- [Mason Python virtual-environment creation](https://github.com/mason-org/mason.nvim/blob/2a6940af80375532e5e9e7c1f2fc6319a1b7a69d/lua/mason-core/installer/managers/pypi.lua).
- [Microsoft's Python installation and Store-shortcut FAQ](https://github.com/MicrosoftDocs/windows-dev-docs/blob/docs/hub/dev-environment/python.md#frequently-asked-questions).
- [Mason LSP version parsing](https://github.com/mason-org/mason-lspconfig.nvim/blob/761d376b5fbe6b21f659432ffadc1205c660176c/lua/mason-lspconfig/features/ensure_installed.lua).
- [Mason installer readiness checks](https://github.com/abhi-k9/mason-tool-installer.nvim/blob/8b6ce59bff24fe930f38f14b4b8dfdb89d73e726/lua/mason-tool-installer/mason.lua).
- [Treesitter source download and compilation](https://github.com/nvim-treesitter/nvim-treesitter/blob/8ba77e79d8d734ac2184bfee0aaff397d3eb7f49/lua/nvim-treesitter/install.lua).
- [Blink native/Lua matcher choices](https://github.com/Saghen/blink.cmp/blob/78336bc89ee5365633bcf754d93df01678b5c08f/lua/blink/cmp/config/fuzzy.lua).
- [Telescope native sorter Makefile](https://github.com/nvim-telescope/telescope-fzf-native.nvim/blob/b25b749b9db64d375d782094e2b9dce53ad53a40/Makefile).
