# Setup reference

[Required tools](#required) · [Platform recipes](#per-platform-install-recipes) · [First-time checklist](#first-time-setup-checklist) · [Setup problems](#stuck-during-setup)

## Prerequisites

For a first online install, start with Neovim and Git. Add ripgrep for
project text search and the tools for [your language](#per-language-quick-guide)
when you need them. Neovim includes Lua. You can edit Lua without installing
another interpreter, LuaRocks or Rust.

Run `:checkhealth config` to see which optional tools the config skipped
and why. After installing missing prerequisites, restart Neovim and check
again. Existing parsers, snippets and basic editing still work while you
set up language tools.

### Required

| Tool                  | Why                                                                  |
|-----------------------|----------------------------------------------------------------------|
| **Neovim ≥ 0.13.0**   | The startup guard in `init.lua` checks this floor. The config uses 0.13 APIs for yank highlighting, LSP document URIs and window resizing. |
| **Git** | Downloads plugins during online setup and updates. Lazy periodically checks for available updates. You choose when to install them. For an offline machine, prepare an [offline seed](../workflows/offline-install.md) first. |

### For automatic parser builds

Tree-sitter parsers let Neovim recognize code structure for highlighting
and navigation. You only need the following tools to build or update parsers.
Files without a parser can still use Vim's basic syntax highlighting.

| Tool | Why |
| --- | --- |
| **tree-sitter CLI ≥ 0.26.1** | Runs grammar builds for nvim-treesitter. See [installation options](#installing-the-tree-sitter-cli). |
| **`tar` and `curl`**  | Download and extract parser sources. Check both commands in the same terminal you use to launch Neovim. |
| **A C compiler**      | Compiles each parser into a shared library. On Windows the CLI can discover installed MSVC C++ Build Tools. To select LLVM, install it and set `CC=clang`. |

### Installing the tree-sitter CLI

Choose one installation method and run `tree-sitter --version` in a fresh
terminal. [nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter#requirements)
requires version **0.26.1 or newer** and advises against the npm package.

1. **Package manager**

   | OS | Install |
   |----|---------|
   | Windows ([scoop](https://scoop.sh)) | `scoop install tree-sitter` |
   | macOS / Linux ([Homebrew](https://brew.sh)) | `brew install tree-sitter` |
   | Arch Linux | `sudo pacman -S tree-sitter` |

   Many Debian/Ubuntu repos still ship an older CLI; use cargo or a release binary instead.

2. **Cargo** works across platforms. Install a current Rust toolchain with [rustup](https://rustup.rs) first.

   ```sh
   cargo install --locked tree-sitter-cli
   ```

   The binary is named `tree-sitter`. Cargo puts it in `~/.cargo/bin` (Windows: `%USERPROFILE%\.cargo\bin`); add that directory to `PATH` if `tree-sitter` isn't found yet.

3. **Prebuilt binary** from <https://github.com/tree-sitter/tree-sitter/releases>

   - Pick the asset for your OS/CPU (`tree-sitter-windows-x64.zip`, `tree-sitter-macos-arm64.gz`, `tree-sitter-linux-x64.gz`, …).
   - Unzip or gunzip it and place `tree-sitter` (or `tree-sitter.exe` on Windows) in a folder that's on your `PATH`.

If `:checkhealth config` warns about the CLI, run `:echo exepath('tree-sitter')`.
Check that Neovim finds the intended executable and that the path does not
point inside `node_modules`.

### Recommended

| Tool        | Used by                                                                 |
|-------------|-------------------------------------------------------------------------|
| `ripgrep`   | `<leader>fg` (live grep), grug-far, scoper                              |
| A Nerd Font | Icons in bufferline / lualine / telescope / neo-tree. Get one from <https://www.nerdfonts.com> and set it as your terminal font. |
| `fd` / `fdfind` | Alternative file-listing backend when ripgrep is unavailable. The configured file finders prefer `rg --files`. |
| `node` + `npm` | Many LSP servers (`ts_ls`, `pyright`, `bashls`, `jsonls`, `yamlls`, `html`/`cssls`) and `prettierd` are JS-based. Use Node.js 24 LTS with npm for these installations. Existing servers only need a compatible Node runtime. The Bash adapter runs on Node and ships as an archive. |
| `python` / `python3` with `venv`/`ensurepip` | Mason installs `clang-format` and `debugpy` from PyPI. On Debian/Ubuntu, also install `python3-venv`. Windows Store aliases must resolve to a working Python 3 installation. |
| `cargo` / `rustup`   | Rust toolchain itself — `rust_analyzer` ships via Mason, but `rustfmt` and `cargo` come from rustup. Blink can use a prebuilt fuzzy matcher or its Lua fallback without Cargo. |
| `lazygit`   | `<leader>tg` floating lazygit terminal                                  |
| `make` or `cmake` | Builds `telescope-fzf-native` with a C toolchain. The Makefile uses `cc` on Unix, **`gcc`** on Windows (MinGW); CMake also supports MSVC. With no suitable build chain the build is skipped and Telescope uses its Lua sorter. `make` also runs the test suite. |
| `gdb` or an appropriate LLDB/MI debugger | Needed for the corresponding cppdbg workflow. The separately installed CodeLLDB adapter bundles LLDB, so it does not require a system `gdb`/`lldb`. |

A distribution package can supply an older Node. Check `node --version`
and `npm --version` in the shell that starts Neovim. Compare the version
with [the tools you selected](../configuration/tooling-configuration.md#nodejs-requirements).

#### Per-language quick guide

Mason installs language servers, formatters and debugger adapters when
their prerequisites are present. Language servers provide semantic features
such as go-to-definition through the Language Server Protocol (LSP).
Debug adapters connect Neovim to a debugger through the Debug Adapter
Protocol (DAP). The table lists the default selections and optional tools.

| Language | Provide on your machine | Language tools | DAP adapter |
|----------|-------------------|-------------------------------------|---------------------------|
| C / C++  | A compiler/SDK to build; a debugger matching the chosen adapter | `clangd` (LSP), `clang-format` (formatter) | `cppdbg`, `codelldb` |
| Rust     | `rustup` (gets you `cargo`, `rustfmt`) | `rust_analyzer` (LSP) — `rustfmt` comes from rustup, not Mason | `codelldb` |
| Python   | Python 3 with `venv` and `ensurepip`, plus Node and npm for Pyright | `pyright` for types and completion, `ruff` for linting, import sorting and formatting | `debugpy`     |
| Lua      | (none — Neovim ships its own) | `lua_ls` (LSP), `stylua` (formatter) | (no DAP)         |
| Bash     | `bash`            | `bashls` (LSP), `shfmt` (formatter) | `bashdb`                  |
| TOML     | `tar` on Linux/macOS or PowerShell on Windows for Mason extraction | [`tombi`](../configuration/tooling-configuration.md#toml-with-tombi) (LSP and formatter) | (none configured) |
| Scheme   | a Scheme implementation to run programs | Treesitter highlighting; no LSP/formatter configured | (none configured) |
| Batch    | Windows cmd to run scripts | No LSP, formatter or parser configured | (none configured) |
| JS / TS  | `node` + `npm`    | `ts_ls` (LSP); `prettierd` (formatter) | (none configured; add an adapter and configuration) |
| Go       | Go toolchain     | `gopls` is optional: select it in `tools.servers` | (none configured) |
| Markdown | Node and npm for Prettierd | `marksman` (LSP); `prettierd` (formatter) | (no DAP)         |

The `mason-tool-installer` spec in `lua/plugins/mason.lua` installs
`stylua`, `clang-format`, `shfmt`, `prettierd` and `shellcheck` (provides bashls's
ShellCheck lint diagnostics), plus the four debug adapters `debugpy`,
`codelldb`, `cpptools` and `bash-debug-adapter`. `ruff` and `tombi` arrive
with their language servers through mason-lspconfig. The rustup
toolchain supplies `rustfmt` on `PATH`. For other tools, use the server/package
selection in `local.lua` or run `:MasonInstall <name>` once. Installing a package
alone does not define an LSP configuration, formatter mapping or debug adapter.

### Optional

| Tool       | What for                                                |
|------------|---------------------------------------------------------|
| `luacheck` | Lint Lua files (`make lint`).                           |
| `stylua`   | Lua formatter; `make format` / `make check` (CI pins version 2.7.0). |
| `procdump` | Windows-only; dumps a frozen nvim process for triage.   |
| ImageMagick | Optional terminal image previews; `magick`, or Unix `convert` + `identify`. See [image previews](../configuration/image-previews.md). |

### Per-platform install recipes

These examples include optional tools. Choose the packages you need and
verify versions with the [checklist](#first-time-setup-checklist).
If you only need the basic editor, install Neovim and Git first.

**Windows with [Scoop](https://scoop.sh)**

```powershell
scoop bucket add main
scoop install neovim git tree-sitter ripgrep fd nodejs lazygit make mingw
# C compiler for treesitter parsers, only if you don't have the MSVC Build Tools:
#   scoop install llvm
#   [Environment]::SetEnvironmentVariable('CC', 'clang', 'User')   # then open a new terminal
# Optional extras:
scoop install bat stylua luarocks gdb
luarocks install luacheck

# Then install a Nerd Font (one-off):
scoop bucket add nerd-fonts
scoop install nerd-fonts/JetBrainsMono-NF
```

`mingw` provides `gcc` for telescope-fzf-native's Makefile. Without a supported
Make toolchain, the spec can select CMake when available; there is no need to
uninstall Make used by other projects. Treesitter parsers are compiled
by the MSVC Build Tools (Visual Studio Build Tools, "Desktop development
with C++"), which are found automatically; with LLVM instead, `CC=clang`
must be set.

**macOS with Homebrew**

```sh
brew install neovim git tree-sitter ripgrep fd node lazygit
brew install --cask font-jetbrains-mono-nerd-font
# Optional extras:
brew install bat stylua luacheck
# CodeLLDB bundles LLDB; Xcode Command Line Tools also provide an lldb executable.
```

Xcode Command Line Tools provide the C compiler (`xcode-select --install` if you haven't already).

**Linux with apt on Debian or Ubuntu**

```sh
sudo apt install git build-essential curl unzip ripgrep fd-find nodejs npm python3 python3-venv
# Install lazygit separately if your distribution/release does not package it:
#   https://github.com/jesseduffield/lazygit#installation
# A clipboard tool, so "+y / "+p reach the system clipboard:
sudo apt install xclip          # X11; on Wayland: sudo apt install wl-clipboard
# Use the upstream Neovim release if your distribution ships a version below 0.13.0.
#   https://github.com/neovim/neovim/releases  (tarball or AppImage)
# tree-sitter CLI: see "Installing the tree-sitter CLI" (often cargo or a
# release binary on Debian/Ubuntu — the apt package is usually too old).
# Optional extras:
sudo apt install gdb luarocks
cargo install stylua --version 2.7.0 --locked
sudo luarocks install luacheck

# Nerd Font: download a release from the GitHub releases page of
# whichever Nerd Font you prefer and drop the .ttf files into
# ~/.local/share/fonts/, then `fc-cache -fv`.
```

`fd` is often called `fdfind` on Debian-based distributions. The config recognizes
both executable names; an interactive shell alias is not needed and would not
affect Neovim's subprocess lookup anyway.

## First-time setup checklist

For a machine without internet, use the [offline install guide](../workflows/offline-install.md).
For an online install, run the shell commands below in the environment
you normally build from. On Windows that may be a Visual Studio developer shell.

1. **Check Neovim and Git.** The remaining commands check optional features.
   ```
   nvim --version       # ≥ 0.13.0
   git --version
   tree-sitter --version   # ≥ 0.26.1, and not the npm package
   tar --version        # optional parser-build prerequisite
   curl --version       # optional parser-build prerequisite
   cc --version         # or clang --version; on Windows the MSVC Build Tools needn't be on PATH
   rg --version         # ripgrep (recommended)
   fd --version         # (recommended)
   ```
   If you contribute Lua changes, also compare `stylua --version` with the
   version in `.github/workflows/ci.yml`.

2. **Clone this repository into the config folder**, or extract the zip into
   its parent folder. See the [install guide](../workflows/install-update-uninstall.md) for platform commands and backup steps.
   Move an existing config aside first.

3. **Launch `nvim`.** Wait for lazy.nvim to install plugins and for any
   builds in progress to finish. Open `:Lazy` to check task status.

4. **Quit and relaunch.** This loads the installed plugins in a fresh process.

5. **Run `:checkhealth config`.** The report lists skipped optional tools.
   Follow the [limited-environment guide](limited-environments.md) to enable
   the features you need. For missing icons, check the terminal's font setting.

6. **Check parsers.** With automatic installation enabled and build tools
   available, parsers install in the background. Wait for installs to finish
   before quitting. Use `:TSInstall <lang>` to retry a failed build or
   `:TSUpdate` to update installed parsers. Plain `:TSInstall` skips installed
   parsers. Use `:TSInstall! <lang>` to force a rebuild, then restart Neovim
   to load the new parser.

7. **Check language tools.** Open `:Mason` to inspect servers, formatters and
   debug adapters. Resolve missing prerequisites before retrying a package
   with `:MasonInstall <name>`.

8. **Try a real file.** For example, if you installed `lua_ls`, open a Lua
   file and try completion and `gd` on a symbol. See the
   [quick start](quick-start.md#first-session) for your next steps.

### Stuck during setup?

| Symptom | First check |
| --- | --- |
| Mason cannot install a package | Inspect `:MasonLog` for the missing tool, network error or proxy failure. |
| Plugin failed to load | Check task errors in `:Lazy` and `:messages`. Press Enter on a plugin in Lazy to see its branch, commit and directory. For a wrong revision, see [rollback](../workflows/install-update-uninstall.md#roll-back). |
| Parser build failed | Check the build error and `:checkhealth config`. Verify the CLI version, compiler and SDK, then retry `:TSInstall <lang>`. |
| Language server did not attach | In the affected file run `:checkhealth vim.lsp`. Check the filetype, project root and whether `:Mason` shows the expected server installed. |

If a parser build says `Lock file … appears stale`, check for other installers
first. Close them and confirm the previous owner has exited. Remove **only
the lock named in the error**, then retry `:TSInstall <lang>`. Cache paths
vary by environment.

When asking for help, review a [`:DiagnosticShare` summary](../workflows/troubleshooting.md#share-diagnostics)
first. For detailed local investigation, `:DiagnosticDump` writes paths,
messages and LSP log tails to a separate file in `stdpath('log')`.
