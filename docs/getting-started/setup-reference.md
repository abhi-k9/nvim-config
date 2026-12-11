# Setup reference

[Required tools](#required) · [Platform recipes](#per-platform-install-recipes) · [First-time checklist](#first-time-setup-checklist) · [Setup problems](#stuck-during-setup)

## Prerequisites

The editor works with a partial development environment. Optional installs and
native builds are skipped when their prerequisites are missing; details stay in
`:checkhealth config`. Existing parsers, editing, snippets, and Lua completion
remain usable. Install missing prerequisites and restart to enable automatic
installation again. You do **not** need a separate Lua, LuaRocks, or Rust
installation to run the config or edit Lua.

### Required

| Tool                  | Why                                                                  |
|-----------------------|----------------------------------------------------------------------|
| **Neovim ≥ 0.13.0**   | The startup guard in `init.lua` checks this floor. The config uses 0.13 APIs for yank highlighting, LSP document URIs and window resizing. |
| **git**               | Online plugin bootstrap and explicit updates. Lazy checks for updates periodically; it does not automatically apply them. A prepared offline seed supports offline startup. |

### For automatic parser builds

Existing and Neovim-bundled parsers work without these. Missing parsers use Vim's
basic syntax highlighting until their build prerequisites are installed.

| Tool | Why |
| --- | --- |
| **tree-sitter CLI ≥ 0.26.1** | nvim-treesitter (`main`) builds parsers with it. See [Installing the tree-sitter CLI](#installing-the-tree-sitter-cli) below. Existing compatible and Neovim-bundled parsers remain usable without it. |
| **`tar` and `curl`**  | Parser source download/extraction. Recent Windows versions provide them; minimal Linux/macOS installations may need packages. Check availability instead of assuming it. |
| **A C compiler**      | Each parser is compiled to a `.so`/`.dll`. On Windows the CLI can discover installed MSVC C++ Build Tools; to select LLVM, install it and set `CC=clang`. Build failures can also involve SDKs, downloads or incompatible grammar/tool versions; inspect the actual error. |

### Installing the tree-sitter CLI

[nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter#requirements) compiles every grammar with the `tree-sitter` executable. You need **0.26.1 or newer** on your `PATH`. Its README asks for a package-manager install, `cargo`, or a [release binary](https://github.com/tree-sitter/tree-sitter/releases) — **not npm**.

Use the first option that works on your machine:

1. **Package manager** (simplest when the version is new enough — check with `tree-sitter --version`):

   | OS | Install |
   |----|---------|
   | Windows ([scoop](https://scoop.sh)) | `scoop install tree-sitter` |
   | macOS / Linux ([Homebrew](https://brew.sh)) | `brew install tree-sitter` |
   | Arch Linux | `sudo pacman -S tree-sitter` |

   Many Debian/Ubuntu repos still ship an older CLI; use cargo or a release binary instead.

2. **Rust / cargo** (cross-platform; install [rustup](https://rustup.rs) first — distro `cargo` packages are often too old to build the CLI):

   ```sh
   cargo install --locked tree-sitter-cli
   ```

   The binary is named `tree-sitter`. Cargo puts it in `~/.cargo/bin` (Windows: `%USERPROFILE%\.cargo\bin`); add that directory to `PATH` if `tree-sitter` isn't found yet.

3. **Prebuilt binary** from <https://github.com/tree-sitter/tree-sitter/releases> (no Rust toolchain needed for the CLI itself):

   - Pick the asset for your OS/CPU (`tree-sitter-windows-x64.zip`, `tree-sitter-macos-arm64.gz`, `tree-sitter-linux-x64.gz`, …).
   - Unzip or gunzip it and place `tree-sitter` (or `tree-sitter.exe` on Windows) in a folder that's on your `PATH`.

**Avoid the npm `tree-sitter-cli` package.** nvim-treesitter advises against it; `:checkhealth config` warns when `exepath('tree-sitter')` points under `node_modules`, or when the version is below 0.26.1.

### Recommended

| Tool        | Used by                                                                 |
|-------------|-------------------------------------------------------------------------|
| `ripgrep`   | `<leader>fg` (live grep), grug-far, scoper                              |
| A Nerd Font | Icons in bufferline / lualine / telescope / neo-tree. Get one from <https://www.nerdfonts.com> and set it as your terminal font. |
| `fd` / `fdfind` | Alternative file-listing backend when ripgrep is unavailable. The configured file finders prefer `rg --files`. |
| `node` + `npm` | Many LSP servers (`ts_ls`, `pyright`, `bashls`, `jsonls`, `yamlls`, `html`/`cssls`) and `prettierd` are JS-based. Automatic installs need both; existing servers only need Node. |
| `python` / `python3` with `venv`/`ensurepip` | Mason installs `clang-format` and `debugpy` from PyPI. On Debian/Ubuntu, also install `python3-venv`. Store aliases on Windows are skipped. |
| `cargo` / `rustup`   | Rust toolchain itself — `rust_analyzer` ships via Mason, but `rustfmt` and `cargo` come from rustup. Blink can use a prebuilt fuzzy matcher or its Lua fallback without Cargo. |
| `lazygit`   | `<leader>tg` floating lazygit terminal                                  |
| `make` or `cmake` | Builds `telescope-fzf-native` with a C toolchain. The Makefile uses `cc` on Unix, **`gcc`** on Windows (MinGW); CMake also supports MSVC. With no suitable build chain the build is skipped and Telescope uses its Lua sorter. `make` also runs the test suite. |
| `gdb` or an appropriate LLDB/MI debugger | Needed for the corresponding cppdbg workflow. The separately installed CodeLLDB adapter bundles LLDB, so it does not require a system `gdb`/`lldb`. |

#### Per-language quick guide

Tools for richer language support are listed below; basic editing does not
require them. Automatic installation depends on the selected tools and their
prerequisites, and each language can work independently of the others.

| Language | Required runtime  | Auto-installed via Mason            | DAP adapter (Mason)       |
|----------|-------------------|-------------------------------------|---------------------------|
| C / C++  | A compiler/SDK to build; a debugger matching the chosen adapter | `clangd` (LSP), `clang-format` (formatter) | `cppdbg`, `codelldb` |
| Rust     | `rustup` (gets you `cargo`, `rustfmt`) | `rust_analyzer` (LSP) — `rustfmt` comes from rustup, not Mason | `codelldb` |
| Python   | `python` (Windows) / `python3` | `pyright` (LSP: types), `ruff` (LSP: lint + import sort, AND conform formatter) | `debugpy`     |
| Lua      | (none — Neovim ships its own) | `lua_ls` (LSP), `stylua` (formatter) | (no DAP)         |
| Bash     | `bash`            | `bashls` (LSP), `shfmt` (formatter) | `bashdb`                  |
| Scheme   | a Scheme implementation to run programs | Treesitter highlighting; no LSP/formatter configured | (none configured) |
| Batch    | Windows cmd to run scripts | No LSP, formatter or parser configured | (none configured) |
| JS / TS  | `node` + `npm`    | `ts_ls` (LSP); `prettierd` (formatter) | (none configured; add an adapter and configuration) |
| Go       | Go toolchain     | `gopls` is optional: select it in `tools.servers` | (none configured) |
| Markdown | (none)            | `marksman` (LSP); `prettierd` (formatter) | (no DAP)         |

The `mason-tool-installer` spec in `lua/plugins/formatting.lua` installs
`stylua`, `clang-format`, `shfmt`, `prettierd` and `shellcheck` (provides bashls's
ShellCheck lint diagnostics), plus the four debug adapters `debugpy`,
`codelldb`, `cpptools` and `bash-debug-adapter`. `ruff` and `taplo` arrive
with their language servers (mason-lspconfig's list in
`lua/plugins/lsp.lua`), and `rustfmt` rides along with the rustup
toolchain and is found on `PATH`. For other tools, use the server/package
selection in `local.lua` or run `:MasonInstall <name>` once. Installing a package
alone does not define an LSP configuration, formatter mapping or debug adapter.

### Optional

| Tool       | What for                                                |
|------------|---------------------------------------------------------|
| `bat`      | Prettier file previews in fzf-lua. (Default is `builtin` for cross-platform safety; switch in `lua/plugins/finder.lua` if you install bat.) |
| `luacheck` | Lint Lua files (`make lint`).                           |
| `stylua`   | Lua formatter; `make format` / `make check` (CI pins version 2.6.0). |
| `procdump` | Windows-only; dumps a frozen nvim process for triage.   |
| ImageMagick | Optional terminal image previews; `magick`, or Unix `convert` + `identify`. See [image previews](../configuration/image-previews.md). |

### Per-platform install recipes

These are the fastest paths I know on each OS to get the **required** tools and the most-loved recommendations. Adjust to taste.

**Windows** (using [scoop](https://scoop.sh)):

```powershell
scoop bucket add main
scoop install neovim git tree-sitter ripgrep fd fzf nodejs lazygit make mingw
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

**macOS** (using Homebrew):

```sh
brew install neovim git tree-sitter ripgrep fd fzf node lazygit
brew install --cask font-jetbrains-mono-nerd-font
# Optional extras:
brew install bat stylua luacheck
# CodeLLDB bundles LLDB; Xcode Command Line Tools also provide an lldb executable.
```

Whatever the OS: run `tree-sitter --version` (must be **0.26.1+**); see
[Installing the tree-sitter CLI](#installing-the-tree-sitter-cli) if it
fails. For matching Lua formatting, check `stylua --version` against the CI pin
in `.github/workflows/ci.yml`. Mason and system packages can install a different version.

Xcode Command Line Tools provide the C compiler (`xcode-select --install` if you haven't already).

**Linux** (Debian/Ubuntu, adapt to your package manager):

```sh
sudo apt install git build-essential curl ripgrep fd-find nodejs npm
# Install lazygit separately if your distribution/release does not package it:
#   https://github.com/jesseduffield/lazygit#installation
# A clipboard tool, so "+y / "+p reach the system clipboard:
sudo apt install xclip          # X11; on Wayland: sudo apt install wl-clipboard
# Neovim and fzf: the distro packages are too old on Debian/Ubuntu
# (Neovim below this config's 0.13.0 floor; Ubuntu 24.04's fzf 0.44 can't
# run some fzf-lua pickers). Use the upstream releases instead:
#   https://github.com/neovim/neovim/releases  (tarball or AppImage)
#   https://github.com/junegunn/fzf/releases   (single binary → ~/.local/bin)
# tree-sitter CLI: see "Installing the tree-sitter CLI" (often cargo or a
# release binary on Debian/Ubuntu — the apt package is usually too old).
# Optional extras:
sudo apt install bat gdb luarocks
cargo install stylua --version 2.6.0 --locked
sudo luarocks install luacheck

# Nerd Font: download a release from the GitHub releases page of
# whichever Nerd Font you prefer and drop the .ttf files into
# ~/.local/share/fonts/, then `fc-cache -fv`.
```

`fd` is often called `fdfind` on Debian-based distributions. The config recognizes
both executable names; an interactive shell alias is not needed and would not
affect Neovim's subprocess lookup anyway.

## First-time setup checklist

Start with the required editor/plugin prerequisites, then enable the optional
features you need. A missing language tool is not a reason to abandon setup.

1. **Check Neovim and Git**, then check optional tools for your workflows in a
   fresh shell. Run these commands separately in your platform's shell:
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
   Neovim/Git are needed for a fresh online install. Missing parser/build or
   language prerequisites skip the corresponding optional installs; review
   `:checkhealth config` and the [limited-environment guide](limited-environments.md).

2. **Clone this repository into the config folder**, or extract the zip into
   its parent folder. See the [install guide](../workflows/install-update-uninstall.md) for platform commands and backup steps.
   Move an existing config aside first. No internet on this machine? Install an offline seed built elsewhere
   instead of steps 3–7: [docs/workflows/offline-install.md](../workflows/offline-install.md).

3. **Launch `nvim`.** lazy.nvim installs itself and enabled plugins. Wait for
   those operations to complete; network speed and supported native builds
   determine how long a fresh install takes.

4. **Quit and relaunch.** Some plugins finalize on the second boot.

5. **Run `:checkhealth config`**, then relevant plugin health checks. Missing
   optional tools are reported even when startup continues quietly. Check font
   rendering separately in your terminal; a Nerd Font is not an executable that
   this health check can install or verify.

6. **Let supported parser installs finish.** With auto-install enabled and its
   prerequisites available, the configured parser list installs in the background.
   Read build errors before retrying `:TSInstall <lang>`; downloads, SDKs and
   grammar/tool compatibility matter as well as the compiler. `:TSUpdate` updates
   installed parsers. Existing compatible parsers work without a build toolchain.

7. **Run `:Mason`** to inspect selected LSP servers, formatters and DAP adapters.
   Check prerequisite skips in `:checkhealth config` before retrying a package
   with `:MasonInstall <name>`; a manual install still needs its prerequisites.

8. **Open a Lua file** and confirm completion + `gd` (go-to-definition)
   work when `lua_ls` is selected and installed. This checks Lua support; other
   languages have independent servers, runtimes and project-root requirements.

### Stuck during setup?

- Mason package failing to install → open `:MasonLog` for the actual
  error. Most failures are missing-toolchain (no `go`, no `node`, no C
  compiler) or network/proxy issues.
- Plugin reports an error you don't recognize → inspect task errors in `:Lazy`
  and `:messages`; `<CR>` on a plugin shows its branch, commit and directory.
  `:Lazy log` shows recent Git updates/commits, not a general error log. If a
  plugin has the wrong revision, see the [rollback guide](../workflows/install-update-uninstall.md#roll-back).
- A parser build fails with `Lock file '…tree-sitter…\lock\<lang>-….lock'
  appears stale` → Neovim was closed while that parser compiled (gitcommit
  can be slow). Close other parser installers and confirm the lock's owner is
  gone before removing that specific lock at the path printed in the error;
  cache roots vary by platform and environment. Then retry `:TSInstall <lang>`.
- Treesitter parsers won't compile → inspect prerequisites and the build error.
  `:checkhealth config` checks the compiler and CLI
  (it flags an npm or pre-0.26.1 CLI); then `:TSInstall <lang>`
  retries. On Windows the MSVC Build Tools are found automatically;
  with LLVM instead, `CC=clang` must be set.
- LSP server not attaching → `:checkhealth vim.lsp` shows the per-buffer
  status. If it shows "no clients", confirm the server is in Mason's
  installed list (`:Mason`).
- Everything else → `:DiagnosticDump` writes configuration/runtime details and
  an LSP log tail to `stdpath('log')`. Review paths, messages and logs for private
  data before sharing a report.
