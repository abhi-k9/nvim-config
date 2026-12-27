# Setup reference

[Install the config](../workflows/install-update-uninstall.md) · [Required tools](#required) · [Platform recipes](#per-platform-install-recipes) · [First-time checklist](#first-time-setup-checklist) · [Setup problems](#stuck-during-setup)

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
| **Git** | Downloads plugins during online setup and updates. Lazy periodically checks for available updates. You choose when to install them. For an offline machine, prepare an [offline kit](../workflows/offline-install.md) first. |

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
   | macOS / Linux ([Homebrew](https://brew.sh)) | `brew install tree-sitter-cli` |
   | Arch Linux | `sudo pacman -S tree-sitter-cli` |

   Check that you installed the CLI. The `tree-sitter` library alone does
   not provide the command on Homebrew or Arch. If your distribution
   lacks a recent CLI, use Cargo or a release binary.

2. **Cargo** works across platforms. Install a current Rust toolchain with [rustup](https://rustup.rs) first.

   ```sh
   cargo install --locked tree-sitter-cli
   ```

   The binary is named `tree-sitter`. Cargo puts it in `~/.cargo/bin` (Windows: `%USERPROFILE%\.cargo\bin`); add that directory to `PATH` if `tree-sitter` isn't found yet.

3. **Prebuilt binary** from <https://github.com/tree-sitter/tree-sitter/releases>

   - Pick the CLI archive for your OS and CPU, such as
     `tree-sitter-cli-windows-x64.zip`, `tree-sitter-cli-macos-arm64.zip`
     or `tree-sitter-cli-linux-x64.zip`.
   - Extract `tree-sitter.exe` (Windows) or `tree-sitter` (macOS/Linux)
     into a directory on `PATH`. For a single compressed `.gz` binary,
     decompress and rename it first. On Unix, grant execute permission
     with `chmod +x tree-sitter` in that directory if needed.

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
| Bash     | Bash, Node and npm | `bashls` (LSP), `shfmt` (formatter) | `bashdb`                  |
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

Choose your platform. Install only missing packages. Open a fresh terminal
and check `nvim --version` and `git --version`. If your package manager
offers an older Neovim, use an [official release](https://github.com/neovim/neovim/releases)
for your OS and CPU. Then [install the config](../workflows/install-update-uninstall.md).
You can return here for optional extras later.

#### Windows

Run in PowerShell or Command Prompt with WinGet.

```cmd
winget install --id Neovim.Neovim --exact
winget install --id Git.Git --exact
```

If you already use [Scoop](https://scoop.sh), `scoop install neovim git`
is an alternative. In PowerShell, pick the extras you want.

| Feature | Scoop command |
| --- | --- |
| Search | `scoop install ripgrep fd` |
| LazyGit | Add the Extras bucket once with `scoop bucket add extras`, then `scoop install extras/lazygit` |
| Parser builds | `scoop install tree-sitter` plus a C compiler |
| Native Telescope sorter | `scoop install make mingw` for Make and GCC, or CMake with MSVC |
| Icons | `scoop bucket add nerd-fonts` then `scoop install nerd-fonts/JetBrainsMono-NF`. Select it in the terminal. |
| Development extras | `scoop install bat stylua luarocks gdb` then `luarocks install luacheck` |

Visual Studio Build Tools with **Desktop development with C++** provide
MSVC. Tree-sitter can discover it automatically. For LLVM instead, use
`scoop install llvm` and set `$env:CC = 'clang'` in PowerShell or
`set "CC=clang"` in Command Prompt before starting Neovim.

#### macOS

With Homebrew, run in Bash, Zsh or Fish. This includes ripgrep for text search.

```sh
brew install neovim git ripgrep
```

- Parser builds need [the Tree-sitter CLI](#installing-the-tree-sitter-cli) and a compiler. Use
  `xcode-select --install` if the Command Line Tools are missing.
  They also provide LLDB. CodeLLDB bundles its own.
- Optional tools include `brew install fd lazygit bat stylua luacheck`.
- For icons, run `brew install --cask font-jetbrains-mono-nerd-font`
  and select it in the terminal.

#### Linux

On Debian or Ubuntu, run these in Bash, Zsh or Fish.

```sh
sudo apt install git ripgrep
apt-cache policy neovim
```

Use `sudo apt install neovim` only if the candidate meets the
[version requirement](#required). Otherwise use the official release
tarball or AppImage. On other distributions, check the version offered by
your package manager before installing.

- For builds and Python tools, use `sudo apt install build-essential curl unzip python3 python3-venv`
  and [install the tree-sitter CLI](#installing-the-tree-sitter-cli).
- `sudo apt install fd-find` provides `fdfind`. The config recognizes it
  without an alias. See [lazygit installation](https://github.com/jesseduffield/lazygit#installation)
  if your distribution lacks the package.
- For clipboard access, use `sudo apt install wl-clipboard` on Wayland
  or `sudo apt install xclip` on X11.
- For icons, put your Nerd Font's `.ttf` files in `~/.local/share/fonts/`,
  run `fc-cache -fv` and select the font in your terminal.
- Optional development tools include `sudo apt install gdb luarocks`,
  `cargo install stylua --version 2.7.0 --locked` and `sudo luarocks install luacheck`.

#### Language runtimes

For the default web, Python and Bash tools, use [Node.js 24 LTS](https://nodejs.org/)
with npm. Check `node --version` and `npm --version` in the shell that
launches Neovim. Distribution packages can supply a different version.
See the [language table](#per-language-quick-guide) and
[Node requirements](../configuration/tooling-configuration.md#nodejs-requirements).

## First-time setup checklist

For a machine without internet, follow the [offline install guide](../workflows/offline-install.md).
For an online install, use the same terminal you start Neovim from.
On Windows this may be a Visual Studio developer shell.

- [ ] **Check the basics.** `nvim --version` reports 0.13.0 or newer and
  `git --version` prints a version. If either command is missing, [install it](#per-platform-install-recipes)
  and check again in a new terminal.
- [ ] **Install once.** Choose [Git](../workflows/install-update-uninstall.md#clone-directly-into-neovims-config-folder)
  or a [release ZIP](../workflows/release-archives.md). When `init.lua`,
  `lua/` and `lazy-lock.json` are together at the config root, continue below.

### First launch

- [ ] **Check which config loaded.** Run `nvim`. Inside Neovim, type
  `:echo $MYVIMRC` and press Enter. Expect the `init.lua` in the folder
  you just installed. If the path is blank or unexpected, check the
  [profile and folder layout](../workflows/install-update-uninstall.md#where-things-live).
- [ ] **Wait for installs.** Open `:Lazy`. Wait until installation and build
  tasks finish. Check `:Mason` for separate package jobs before quitting. Plugins waiting for first use can still appear as unloaded.
  Check any failed tasks and `:messages` [before retrying](#stuck-during-setup).
- [ ] **Restart.** Quit with `:qa` and run `nvim` again. `:ConfigHelp install`
  should open this config’s installation guide. Press `q` to return.
- [ ] **Check readiness.** Run `:checkhealth config`. Review the sections
  for features you want. Missing optional tools can wait. See
  [working with a limited setup](limited-environments.md) or
  [try editing a file](quick-start.md#first-session).

### Optional feature checks

Run only the checks for features you plan to use.

- [ ] **Project search.** In the terminal, `rg --version` prints a version.
  Check `fd --version` or `fdfind --version` if installed. In a project,
  `<leader>fg` should find a known word in a saved, visible source file.
- [ ] **Parsers.** For local builds check `tree-sitter --version` (0.26.1+),
  `tar --version`, `curl --version` (`curl.exe --version` in Windows PowerShell)
  and your [compiler](#for-automatic-parser-builds). Wait for background builds.
  Open a file in the target language and run `:InspectTree`. Expect a tree
  of syntax nodes. Use `:TSInstall <lang>` to retry a missing parser,
  `:TSInstall! <lang>` to rebuild one or `:TSUpdate` to refresh installed
  parsers. Replace `<lang>` with the parser name and restart after a build.
- [ ] **Language tools.** `:Mason` should list the packages you chose as
  installed. Fix missing prerequisites before retrying `:MasonInstall <name>`.
  An external executable may work without a Mason package.
- [ ] **Navigation.** Open a source file and run `:checkhealth vim.lsp`.
  Look for the expected client on this buffer. Try `gd` on a reference to
  a known function. It should take you to the definition.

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
