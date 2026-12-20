# Neovim stabilization checklist

This report records **487 tracked files** in three review branches. Links point to the exact source revisions. The report lives on a separate branch so it stays out of the installed profile.

| Repository | Base | Candidate | Files | Lines |
|---|---|---|---:|---:|
| [nvim-config](https://github.com/abhi-k9/nvim-config/compare/9bcbe956b646a3b4f7937c215706bd5e518efc7c...cec5ccbc653692faace21bd622ebca0f7d21c7a8) | [`9bcbe956b6`](https://github.com/abhi-k9/nvim-config/commit/9bcbe956b646a3b4f7937c215706bd5e518efc7c) | [`cec5ccbc65`](https://github.com/abhi-k9/nvim-config/commit/cec5ccbc653692faace21bd622ebca0f7d21c7a8) | 367 | 71,705 |
| [nvim-dap-ui](https://github.com/abhi-k9/nvim-dap-ui/compare/214b2e987537bc967cab1a5d5617a9e1658c7c87...7acc4245973c6ac62a5968b52574bed38cf443e4) | [`214b2e9875`](https://github.com/abhi-k9/nvim-dap-ui/commit/214b2e987537bc967cab1a5d5617a9e1658c7c87) | [`7acc424597`](https://github.com/abhi-k9/nvim-dap-ui/commit/7acc4245973c6ac62a5968b52574bed38cf443e4) | 86 | 13,721 |
| [nvim-dap-virtual-text](https://github.com/abhi-k9/nvim-dap-virtual-text/compare/6d94c35ab0069bd2e1772245fab56dcf6de25a3b...e9befd3b53776f937f0501199d05bf14c5ebc0ab) | [`6d94c35ab0`](https://github.com/abhi-k9/nvim-dap-virtual-text/commit/6d94c35ab0069bd2e1772245fab56dcf6de25a3b) | [`e9befd3b53`](https://github.com/abhi-k9/nvim-dap-virtual-text/commit/e9befd3b53776f937f0501199d05bf14c5ebc0ab) | 34 | 4,560 |

## What changed and how it was checked

- [x] **Source identity.** Reproduced a jump and an annotation missing their target when a `file:/` URI contained `?from=https://example.org`. Both resolvers now read the authority only at the beginning. A paired fixture checks ordinary file URIs, a nested URL, the literal `sample[1].lua` beside `sample1.lua`, a real `x = 42` extmark, unchanged disk contents and a modified buffer. The old pins failed the extended test.
- [x] **Buffer lifecycle.** Verified active and hidden sources opened with events suppressed, rename without a tick change, stale inspection, unload, wipeout, file replacement, changed symlink destinations and no new buffers on a render miss. Malformed names fail without navigating. Session-specific adapter references and opaque custom URIs remain separate.
- [x] **Debug sessions.** Exercised Lua, C++, PHP and Python Tree-sitter fixtures, real debugpy stop and step, member lookup, breakpoint indicators, stack navigation, stale responses, expansion choices, paging, layout ownership, hidden panels and exit handling. Checked that unrelated variable replies produce zero identifier reads.
- [x] **Session restoration.** Four delayed-restart cases observed the new editor before the previous save completed. The fixture now waits for the public restore or skip hook. Covered ordinary, review, timeout and draft restarts. Kept the concurrent breakpoint persistence work and the matching session fixture.
- [x] **Diagnostic privacy.** Reproduced argument disclosure, then exercised separate and inline flags, shared tables, single-string arguments and cycles. Raw dumps remain deliberately sensitive. Arbitrary prose or unknown application flags can still contain private data.
- [x] **Windows tar selection.** Reproduced a same-size, same-timestamp replacement. Compared bytes in bounded blocks and shared validation between startup and read-only health. Exercised overlap, unexpected siblings, semicolon paths and cache repair with local fixtures. Native Windows execution remains open.
- [x] **Build inputs.** Verified the immutable DAP protocol schema before model generation. Tested a changed file and HTTP errors. Offline and downloaded inputs produced identical Lua types. Clean MiniDoc and an offline Docker run produced matching Vim help. Removed the unused UI semantic-release file and kept its hosted workflow intact.
- [x] **Documentation.** Checked local Markdown and HTML links and fragments, keymaps, command names, templates, upgrade notes and health guidance. Updated both debugger cheat sheets, installation instructions, contributor steps and stale lockfile references. Removed repeated toolbar history. Existing user migration notes and license notices remain.
- [x] **Repository hygiene.** Reviewed pattern matches for machine paths, credentials, addresses, private keys and personal contact details in tracked text. Remaining examples included reserved test addresses, loopback, example paths and version strings. No confirmed live credential was identified. This review does not cover Git history, ignored user settings, build products or external logs.

## Local test evidence

| Check | Result |
|---|---|
| Config `make check-docs` and `make ci` on Linux with Neovim 0.13.0 | 1,744 passing Plenary cases including Scoper, 159 passing Python cases. Two Windows-only Lua cases and one Windows-only Python case remain unverified. |
| DAP UI on 0.12.0, 0.12.7 and 0.13.0 | 194 passing cases per version with locked dependencies, real debugpy smoke and redraw profile. Repeated the 0.13.0 suite with the workflow’s Plenary pin. Three protocol generator tests. |
| Virtual text on the same releases | 12 headless invocations per release plus debugpy. LuaLS, Luacheck and StyLua passed. |
| Additional locked plugin suites | AutoSession 344 Plenary and 15 mini.test cases, persistent-breakpoints 86, Toggleterm 140 plus terminal parity, WhichKey 138, Mason installer regression suite. |
| Reproducibility | Checked all 47 origins, SHAs and tracked-file status in four isolated installs, including a fresh clone of the published branch. The configured loader used those directories. Confirmed 16 live module origins. Reviewed 22 Mason defaults with zero actionable Node requirement changes. |
| Portable stress | 100 lifecycle and 100 terminal iterations in 12.66 s. Buffers 10 → 10, windows 2 → 2, timers 9 → 7, toolbar handlers 4 → 4. |
| Idle cleanup | Built-in `matchparen` handlers reached 756 during busy processing and fell to 10 at SafeState. No ungrouped handler growth. |

### Performance

Linux x86-64 local measurements are informational. Five independent source benchmark runs each measure 101 batches of ten operations. Values below are medians of the five run medians in microseconds. The harness checks the final extmark count and unchanged buffer inventory.

| Loaded inventory | Exact lookup | Missing source | Full refresh |
|---:|---:|---:|---:|
| 10 | 0.58 | 3.36 | 18.94 |
| 2000 | 0.58 | 2.56 | 17.76 |

The UI profile on Neovim 0.13.0 measured an unchanged redraw at 0.654 ms with zero stackTrace and zero variables requests. Five alternating cold and warm cache pairs measured median init-to-enter times of 137.35 and 61.65 ms. The OS cache was left intact. Host load varies.

## Reserved for the shared GitHub run

- [ ] Run [the manual config workflow](https://github.com/abhi-k9/nvim-config/actions/workflows/ci.yml) once on `chore/stabilization-review` with stress and performance enabled. This matrix covers Windows, macOS and Linux smoke, timing and stress, native offline seeds on Windows and macOS, and the Windows PDB and clangd fixture. Manual dispatch skips the ordinary unit-test jobs. The three Windows-only unit cases remain unverified on Linux.
- [ ] Review the hosted result before any default-branch changes. Keep plugin review refs reachable until their commits have landed and the config pins can be checked again.

## Dependency checklist

At verification, all 47 installed revisions matched their selected remote refs. The two debugger plugins use candidate commits for joint testing. Blink follows the latest stable release selected by the profile.

| Installed plugin | Selected ref | Commit |
|---|---|---|
| ✓ atone.nvim | `main` | [`f0f92d6e639d`](https://github.com/XXiaoA/atone.nvim/commit/f0f92d6e639d97e1fa653bc69807ed839c390023) |
| ✓ auto-session | `main` | [`33884d02f485`](https://github.com/abhi-k9/auto-session/commit/33884d02f4857d9856830aaed013133b19a3a4b1) |
| ✓ blink.cmp | `v1.10.2` | [`78336bc89ee5`](https://github.com/saghen/blink.cmp/commit/78336bc89ee5365633bcf754d93df01678b5c08f) |
| ✓ blink.indent | `main` | [`2e9c9768affe`](https://github.com/saghen/blink.indent/commit/2e9c9768affeaf3a48b2dc329eb59763012f79f6) |
| ✓ bufferline.nvim | `main` | [`caa528c943c3`](https://github.com/abhi-k9/bufferline.nvim/commit/caa528c943c3b6321a65420da02daf70aab65385) |
| ✓ catppuccin | `main` | [`df22a7035ee1`](https://github.com/catppuccin/nvim/commit/df22a7035ee14966a4d3ed0af104d302d3c73a30) |
| ✓ conform.nvim | `master` | [`d016443b1275`](https://github.com/stevearc/conform.nvim/commit/d016443b1275c990cb7b278777e1129ee403191f) |
| ✓ diffview-plus.nvim | `main` | [`1b6da475fb7d`](https://github.com/dlyongemallo/diffview-plus.nvim/commit/1b6da475fb7dc37f3182b2f9491de0d2c49dcfc1) |
| ✓ flash.nvim | `main` | [`63230c1f924a`](https://github.com/abhi-k9/flash.nvim/commit/63230c1f924a697b4bd3a37525323fabc76b0575) |
| ✓ friendly-snippets | `main` | [`7a1c9f7897a4`](https://github.com/rafamadriz/friendly-snippets/commit/7a1c9f7897a4eb078b157a04c7af81e5869215b1) |
| ✓ gitsigns.nvim | `main` | [`af9d944f1975`](https://github.com/lewis6991/gitsigns.nvim/commit/af9d944f1975414b5642cc189fb80af65f04d547) |
| ✓ grug-far.nvim | `main` | [`91b7e58b6ffc`](https://github.com/MagicDuck/grug-far.nvim/commit/91b7e58b6ffc6ddad5acb7a7c1df21257724449e) |
| ✓ lazy.nvim | `main` | [`306a05526ada`](https://github.com/folke/lazy.nvim/commit/306a05526ada86a7b30af95c5cc81ffba93fef97) |
| ✓ lazydev.nvim | `main` | [`ff2cbcba459b`](https://github.com/folke/lazydev.nvim/commit/ff2cbcba459b637ec3fd165a2be59b7bbaeedf0d) |
| ✓ lualine.nvim | `master` | [`221ce6b2d999`](https://github.com/nvim-lualine/lualine.nvim/commit/221ce6b2d999187044529f49da6554a92f740a96) |
| ✓ mason-lspconfig.nvim | `main` | [`761d376b5fbe`](https://github.com/mason-org/mason-lspconfig.nvim/commit/761d376b5fbe6b21f659432ffadc1205c660176c) |
| ✓ mason-tool-installer.nvim | `main` | [`8b6ce59bff24`](https://github.com/abhi-k9/mason-tool-installer.nvim/commit/8b6ce59bff24fe930f38f14b4b8dfdb89d73e726) |
| ✓ mason.nvim | `main` | [`2a6940af8037`](https://github.com/mason-org/mason.nvim/commit/2a6940af80375532e5e9e7c1f2fc6319a1b7a69d) |
| ✓ mini.align | `main` | [`b66a8300762b`](https://github.com/nvim-mini/mini.align/commit/b66a8300762ba0ec34236c995f6d45031f9d089c) |
| ✓ mini.surround | `main` | [`77f376bdebb3`](https://github.com/nvim-mini/mini.surround/commit/77f376bdebb3440ad13bc40b48062b29bccb7577) |
| ✓ neo-tree.nvim | `main` | [`0375b1b63cf8`](https://github.com/nvim-neo-tree/neo-tree.nvim/commit/0375b1b63cf86310840abe85cd55aa2a4317bba3) |
| ✓ neogen | `main` | [`d3e92c3d4925`](https://github.com/abhi-k9/neogen/commit/d3e92c3d492533ad060256ef00c4925fa513a02a) |
| ✓ nui.nvim | `main` | [`10fc361835c8`](https://github.com/MunifTanjim/nui.nvim/commit/10fc361835c856ba4233ef5ea135b919bf3dce97) |
| ✓ nvim-autopairs | `master` | [`f44225babc62`](https://github.com/windwp/nvim-autopairs/commit/f44225babc62e66ab77e4a9ab3af5223cbe518e4) |
| ✓ nvim-dap | `master` | [`844fb68fb871`](https://github.com/mfussenegger/nvim-dap/commit/844fb68fb8716fb85e68e133668f4f195ac7aa5f) |
| ✓ nvim-dap-ui | `chore/stabilization-review` | [`7acc4245973c`](https://github.com/abhi-k9/nvim-dap-ui/commit/7acc4245973c6ac62a5968b52574bed38cf443e4) |
| ✓ nvim-dap-virtual-text | `chore/stabilization-review` | [`e9befd3b5377`](https://github.com/abhi-k9/nvim-dap-virtual-text/commit/e9befd3b53776f937f0501199d05bf14c5ebc0ab) |
| ✓ nvim-lspconfig | `master` | [`6658acf2ccc5`](https://github.com/neovim/nvim-lspconfig/commit/6658acf2ccc5234cc779207df69e0c82abb6b5f4) |
| ✓ nvim-nio | `master` | [`edcc181a8753`](https://github.com/nvim-neotest/nvim-nio/commit/edcc181a875301dd21840189aa2f2f9ad69fc172) |
| ✓ nvim-scrollview | `main` | [`ce007c654e6a`](https://github.com/dstein64/nvim-scrollview/commit/ce007c654e6af5f9dc5a8c92ea300e623fface1a) |
| ✓ nvim-treesitter | `main` | [`ac130d8d0b6b`](https://github.com/nvim-treesitter/nvim-treesitter/commit/ac130d8d0b6bbcd7e1bb77c350790739557b224b) |
| ✓ nvim-treesitter-context | `master` | [`020b45f4e7ae`](https://github.com/nvim-treesitter/nvim-treesitter-context/commit/020b45f4e7ae427bbd1f2379079c13b34319fd3b) |
| ✓ nvim-treesitter-textobjects | `main` | [`5c7b0263797d`](https://github.com/nvim-treesitter/nvim-treesitter-textobjects/commit/5c7b0263797dfd1bd6202f2b219f3b53a80b2187) |
| ✓ nvim-ufo | `main` | [`25b8903efc8a`](https://github.com/abhi-k9/nvim-ufo/commit/25b8903efc8a01dab28b17ac4cd544694aae9d3c) |
| ✓ nvim-web-devicons | `master` | [`a4ae0b8c865d`](https://github.com/nvim-tree/nvim-web-devicons/commit/a4ae0b8c865d28e45eb364168ec0548cc54ab82b) |
| ✓ persistent-breakpoints.nvim | `main` | [`7c843f52cebc`](https://github.com/abhi-k9/persistent-breakpoints.nvim/commit/7c843f52cebcc4fe33497831dd3680bfc4f32c33) |
| ✓ plenary.nvim | `master` | [`471589ab56b3`](https://github.com/abhi-k9/plenary.nvim/commit/471589ab56b3eaf46c9200fc216b6dae57cab808) |
| ✓ render-markdown.nvim | `main` | [`d0eec7553205`](https://github.com/MeanderingProgrammer/render-markdown.nvim/commit/d0eec75532054052517b493f70d9e804fb40a35c) |
| ✓ scope.nvim | `main` | [`c8e2d3325f85`](https://github.com/abhi-k9/scope.nvim/commit/c8e2d3325f85c7ff05b1b390fe9d493fa7f9ae1a) |
| ✓ scoper-lua | `main` | [`87a344ced2f0`](https://github.com/abhi-k9/scoper-lua/commit/87a344ced2f096fc8409b3f0b9d462764a0184b6) |
| ✓ snacks.nvim | `main` | [`c3c86b1f7bd0`](https://github.com/folke/snacks.nvim/commit/c3c86b1f7bd0b5da81f04d6a36b137ae50f2f44e) |
| ✓ telescope-fzf-native.nvim | `main` | [`b25b749b9db6`](https://github.com/nvim-telescope/telescope-fzf-native.nvim/commit/b25b749b9db64d375d782094e2b9dce53ad53a40) |
| ✓ telescope.nvim | `master` | [`1e1bab730218`](https://github.com/nvim-telescope/telescope.nvim/commit/1e1bab730218eaf97fce743be3f56e51075928ac) |
| ✓ todo-comments.nvim | `main` | [`953f98294df4`](https://github.com/abhi-k9/todo-comments.nvim/commit/953f98294df434b528df354d39ff17f9b2d9e488) |
| ✓ toggleterm.nvim | `main` | [`aa43f963d787`](https://github.com/abhi-k9/toggleterm.nvim/commit/aa43f963d7873877a4222175431ee5d49f14534f) |
| ✓ trouble.nvim | `main` | [`e895a3881828`](https://github.com/abhi-k9/trouble.nvim/commit/e895a388182875b8e760bcc9b474198b8a6bbba2) |
| ✓ which-key.nvim | `main` | [`a701d1c49d92`](https://github.com/abhi-k9/which-key.nvim/commit/a701d1c49d925860fff33a347e790f0f6f1ccc77) |

Live module origins were checked for `auto-session`, `mason-tool-installer`, `dap`, `dapui`, `dapui.client.lib`, `dapui.source`, `nvim-dap-virtual-text`, `nvim-dap-virtual-text.members`, `nvim-dap-virtual-text.renderer`, `nvim-dap-virtual-text.source`, `nio`, `nvim-treesitter`, `persistent-breakpoints.api`, `plenary.path`, `toggleterm`, `which-key`.

## File checklist

The selection excludes compiler outputs, downloaded parsers, plugin cache contents, ignored test data and the report itself. Tracked generated help and protocol declarations are included because they ship to users.

A checkmark records completion of the listed checks. Every tracked file received UTF-8, control-character, conflict-marker and privacy scans. The table names additional checks. The file links pin the reviewed bytes. Focused code review covered the change areas above, integration fixtures and their callers. A scan does not imply a manual line-by-line review or execution of every branch.

The sweep included 378 Lua inputs, 20 Python inputs, 44 Markdown or HTML files, 9 shell scripts and 5 workflows. The docs gate checks related inventories as a group. Local links and anchors were checked separately. Duplicate-fragment and local module scans were used to find review candidates. The dynamic DAP UI element import was verified against the loader.

The retired UI file [`.releaserc.json`](https://github.com/abhi-k9/nvim-dap-ui/blob/214b2e987537bc967cab1a5d5617a9e1658c7c87/.releaserc.json) is excluded from the totals. No release workflow used that leftover configuration.

### nvim-config · 367 files

<details>
<summary>.githooks · 1 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [.githooks/pre-commit](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/.githooks/pre-commit) | 67 | ShellCheck |

</details>

<details>
<summary>.github · 3 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [.github/workflows/ci.yml](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/.github/workflows/ci.yml) | 380 | YAML, actionlint |
| ✓ [.github/workflows/dependencies.yml](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/.github/workflows/dependencies.yml) | 51 | diff review, YAML, actionlint |
| ✓ [.github/workflows/release.yml](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/.github/workflows/release.yml) | 57 | YAML, actionlint |

</details>

<details>
<summary>Top level · 10 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [.editorconfig](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/.editorconfig) | 46 | Baseline scans |
| ✓ [.gitattributes](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/.gitattributes) | 4 | Baseline scans |
| ✓ [.gitignore](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/.gitignore) | 25 | Baseline scans |
| ✓ [.luacheckrc](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/.luacheckrc) | 48 | Lua syntax |
| ✓ [CHANGES.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/CHANGES.md) | 40 | diff review, links, anchors |
| ✓ [Makefile](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/Makefile) | 72 | Baseline scans |
| ✓ [README.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/README.md) | 150 | links, anchors |
| ✓ [init.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/init.lua) | 42 | Lua syntax, Luacheck, StyLua |
| ✓ [lazy-lock.json](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lazy-lock.json) | 49 | diff review, JSON |
| ✓ [stylua.toml](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/stylua.toml) | 11 | TOML |

</details>

<details>
<summary>doc · 2 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [doc/config-keymaps.txt](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/doc/config-keymaps.txt) | 121 | docs gate |
| ✓ [doc/tags](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/doc/tags) | 1 | docs gate |

</details>

<details>
<summary>docs · 48 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [docs/README.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/README.md) | 58 | links, anchors, docs gate |
| ✓ [docs/cheatsheets/clang-settings-reference.html](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/cheatsheets/clang-settings-reference.html) | 91 | HTML, links, anchors, docs gate |
| ✓ [docs/cheatsheets/clang-tools.html](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/cheatsheets/clang-tools.html) | 133 | HTML, links, anchors, docs gate |
| ✓ [docs/cheatsheets/cpp-diagnostics.html](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/cheatsheets/cpp-diagnostics.html) | 195 | HTML, links, anchors, docs gate |
| ✓ [docs/cheatsheets/debugging.html](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/cheatsheets/debugging.html) | 280 | diff review, HTML, links, anchors, docs gate |
| ✓ [docs/cheatsheets/keymaps.html](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/cheatsheets/keymaps.html) | 571 | HTML, links, anchors, docs gate |
| ✓ [docs/cheatsheets/keymaps.json](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/cheatsheets/keymaps.json) | 318 | JSON, docs gate |
| ✓ [docs/cheatsheets/layout.css](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/cheatsheets/layout.css) | 153 | docs gate |
| ✓ [docs/cheatsheets/plugins.html](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/cheatsheets/plugins.html) | 779 | diff review, HTML, links, anchors, docs gate |
| ✓ [docs/cheatsheets/vs-to-nvim.html](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/cheatsheets/vs-to-nvim.html) | 794 | HTML, links, anchors, docs gate |
| ✓ [docs/cheatsheets/workflows.html](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/cheatsheets/workflows.html) | 434 | HTML, links, anchors, docs gate |
| ✓ [docs/configuration/config-reference.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/configuration/config-reference.md) | 367 | links, anchors, docs gate |
| ✓ [docs/configuration/customization.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/configuration/customization.md) | 241 | links, anchors, docs gate |
| ✓ [docs/configuration/debug-terminal-configuration.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/configuration/debug-terminal-configuration.md) | 469 | diff review, links, anchors, docs gate |
| ✓ [docs/configuration/editing-ui-configuration.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/configuration/editing-ui-configuration.md) | 452 | links, anchors, docs gate |
| ✓ [docs/configuration/image-previews.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/configuration/image-previews.md) | 133 | links, anchors, docs gate |
| ✓ [docs/configuration/search-session-configuration.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/configuration/search-session-configuration.md) | 779 | links, anchors, docs gate |
| ✓ [docs/configuration/tooling-configuration.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/configuration/tooling-configuration.md) | 453 | links, anchors, docs gate |
| ✓ [docs/development/ci-troubleshooting.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/development/ci-troubleshooting.md) | 200 | links, anchors, docs gate |
| ✓ [docs/development/contributing.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/development/contributing.md) | 80 | links, anchors, docs gate |
| ✓ [docs/development/diffview-notes.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/development/diffview-notes.md) | 277 | links, anchors, docs gate |
| ✓ [docs/development/testing.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/development/testing.md) | 1325 | links, anchors, docs gate |
| ✓ [docs/getting-started/context-help.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/getting-started/context-help.md) | 209 | links, anchors, docs gate |
| ✓ [docs/getting-started/limited-environments.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/getting-started/limited-environments.md) | 120 | diff review, links, anchors, docs gate |
| ✓ [docs/getting-started/quick-start.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/getting-started/quick-start.md) | 175 | links, anchors, docs gate |
| ✓ [docs/getting-started/setup-reference.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/getting-started/setup-reference.md) | 259 | links, anchors, docs gate |
| ✓ [docs/getting-started/visual-studio-migration.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/getting-started/visual-studio-migration.md) | 543 | links, anchors, docs gate |
| ✓ [docs/scoper/glob-cheatsheet.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/scoper/glob-cheatsheet.md) | 73 | links, anchors, docs gate |
| ✓ [docs/scoper/scoper-core-notes.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/scoper/scoper-core-notes.md) | 336 | links, anchors, docs gate |
| ✓ [docs/scoper/scoper-integration-notes.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/scoper/scoper-integration-notes.md) | 299 | links, anchors, docs gate |
| ✓ [docs/scoper/scoper-project-config.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/scoper/scoper-project-config.md) | 134 | links, anchors, docs gate |
| ✓ [docs/templates/cpp/.clang-format](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/templates/cpp/.clang-format) | 110 | docs gate, YAML |
| ✓ [docs/templates/cpp/.clang-tidy](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/templates/cpp/.clang-tidy) | 72 | docs gate, YAML |
| ✓ [docs/templates/cpp/.clangd](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/templates/cpp/.clangd) | 25 | docs gate, YAML |
| ✓ [docs/templates/cpp/README.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/templates/cpp/README.md) | 57 | links, anchors, docs gate |
| ✓ [docs/templates/cpp/clang-format.example](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/templates/cpp/clang-format.example) | 181 | docs gate, YAML |
| ✓ [docs/templates/cpp/clang-tidy.example](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/templates/cpp/clang-tidy.example) | 145 | docs gate, YAML |
| ✓ [docs/templates/cpp/clangd.example](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/templates/cpp/clangd.example) | 240 | docs gate, YAML |
| ✓ [docs/templates/dap/launch.json.example](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/templates/dap/launch.json.example) | 428 | docs gate, JSON with comments |
| ✓ [docs/templates/nvim/local.json.example](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/templates/nvim/local.json.example) | 18 | JSON, docs gate |
| ✓ [docs/templates/nvim/local.lua.example](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/templates/nvim/local.lua.example) | 23 | Lua syntax, docs gate |
| ✓ [docs/workflows/breakpoint-persistence.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/workflows/breakpoint-persistence.md) | 119 | links, anchors, docs gate |
| ✓ [docs/workflows/git-review.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/workflows/git-review.md) | 218 | links, anchors, docs gate |
| ✓ [docs/workflows/install-update-uninstall.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/workflows/install-update-uninstall.md) | 616 | links, anchors, docs gate |
| ✓ [docs/workflows/offline-install.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/workflows/offline-install.md) | 447 | links, anchors, docs gate |
| ✓ [docs/workflows/state-files.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/workflows/state-files.md) | 379 | links, anchors, docs gate |
| ✓ [docs/workflows/swap-files.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/workflows/swap-files.md) | 305 | links, anchors, docs gate |
| ✓ [docs/workflows/troubleshooting.md](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/docs/workflows/troubleshooting.md) | 463 | diff review, links, anchors, docs gate |

</details>

<details>
<summary>lua · 81 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [lua/config/autocmds/bigfile.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/autocmds/bigfile.lua) | 81 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/autocmds/editing.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/autocmds/editing.lua) | 213 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/autocmds/folds.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/autocmds/folds.lua) | 254 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/autocmds/glue.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/autocmds/glue.lua) | 27 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/autocmds/init.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/autocmds/init.lua) | 12 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/autocmds/lsplog.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/autocmds/lsplog.lua) | 25 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/autocmds/swap.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/autocmds/swap.lua) | 170 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/bigfile_lsp.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/bigfile_lsp.lua) | 29 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/bigfile_recovery.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/bigfile_recovery.lua) | 193 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/buffer_menu.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/buffer_menu.lua) | 207 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/buffer_picker.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/buffer_picker.lua) | 291 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/bufferline.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/bufferline.lua) | 108 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/commands.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/commands.lua) | 66 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/dap.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/dap.lua) | 512 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/dap_launch.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/dap_launch.lua) | 355 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/dap_ui_layout.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/dap_ui_layout.lua) | 190 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/diagnostic_share.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/diagnostic_share.lua) | 183 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/diagnostic_values.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/diagnostic_values.lua) | 119 | diff review, Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/diagnostics.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/diagnostics.lua) | 400 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/format_info.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/format_info.lua) | 355 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/format_policy.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/format_policy.lua) | 93 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/git_review.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/git_review.lua) | 395 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/grep_history.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/grep_history.lua) | 66 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/guides.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/guides.lua) | 368 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/health.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/health.lua) | 395 | diff review, Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/health_probes.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/health_probes.lua) | 93 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/health_reminder.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/health_reminder.lua) | 148 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/health_tools.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/health_tools.lua) | 313 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/icons.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/icons.lua) | 61 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/images.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/images.lua) | 359 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/keymap_picker.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/keymap_picker.lua) | 258 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/keymaps.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/keymaps.lua) | 339 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/lazy.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/lazy.lua) | 204 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/lsp_bindings.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/lsp_bindings.lua) | 242 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/lsp_format.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/lsp_format.lua) | 120 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/mapping_owner.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/mapping_owner.lua) | 90 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/node.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/node.lua) | 69 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/options.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/options.lua) | 162 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/plugin_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/plugin_spec.lua) | 78 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/readonly.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/readonly.lua) | 104 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/scoper_explorer.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/scoper_explorer.lua) | 356 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/search.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/search.lua) | 176 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/session.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/session.lua) | 201 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/session_panels.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/session_panels.lua) | 242 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/session_review.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/session_review.lua) | 66 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/settings.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/settings.lua) | 424 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/settings_report.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/settings_report.lua) | 149 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/settings_schema.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/settings_schema.lua) | 145 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/settings_validate.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/settings_validate.lua) | 316 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/swap.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/swap.lua) | 161 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/swap_commands.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/swap_commands.lua) | 294 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/swap_ownership.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/swap_ownership.lua) | 154 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/tool_intent.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/tool_intent.lua) | 289 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/tooling.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/tooling.lua) | 452 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/util.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/util.lua) | 404 | diff review, Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/windows_tar.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/windows_tar.lua) | 132 | diff review, Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/config/workspace.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/config/workspace.lua) | 461 | diff review, Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/atone.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/atone.lua) | 54 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/colorscheme.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/colorscheme.lua) | 68 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/completion.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/completion.lua) | 214 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/dap.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/dap.lua) | 355 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/editor.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/editor.lua) | 236 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/explorer.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/explorer.lua) | 367 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/finder.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/finder.lua) | 398 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/folding.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/folding.lua) | 89 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/formatting.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/formatting.lua) | 160 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/git.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/git.lua) | 246 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/images.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/images.lua) | 27 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/lazydev.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/lazydev.lua) | 17 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/lsp.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/lsp.lua) | 135 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/mason.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/mason.lua) | 172 | diff review, Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/neogen.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/neogen.lua) | 35 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/scoper.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/scoper.lua) | 41 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/scrollbar.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/scrollbar.lua) | 305 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/search.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/search.lua) | 122 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/session.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/session.lua) | 148 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/terminal.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/terminal.lua) | 157 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/treesitter.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/treesitter.lua) | 363 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/trouble.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/trouble.lua) | 59 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/ui.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/ui.lua) | 300 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/plugins/which-key.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/lua/plugins/which-key.lua) | 153 | Lua imports, Lua syntax, Luacheck, StyLua |

</details>

<details>
<summary>scripts · 13 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [scripts/audit-dependencies.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/scripts/audit-dependencies.py) | 257 | Python AST, shell arguments, Ruff core |
| ✓ [scripts/audit-node-requirements.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/scripts/audit-node-requirements.py) | 356 | Python AST, shell arguments, Ruff core |
| ✓ [scripts/check-docs.sh](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/scripts/check-docs.sh) | 285 | ShellCheck |
| ✓ [scripts/ci-run.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/scripts/ci-run.py) | 88 | Python AST, shell arguments, Ruff core |
| ✓ [scripts/keymap-index.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/scripts/keymap-index.py) | 85 | Python AST, shell arguments, Ruff core |
| ✓ [scripts/offline-kit.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/scripts/offline-kit.lua) | 39 | Lua syntax, Luacheck, StyLua |
| ✓ [scripts/offline-kit.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/scripts/offline-kit.py) | 748 | Python AST, shell arguments, Ruff core |
| ✓ [scripts/offline-seed-check.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/scripts/offline-seed-check.lua) | 58 | Lua syntax, Luacheck, StyLua |
| ✓ [scripts/offline-seed.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/scripts/offline-seed.py) | 1347 | Python AST, shell arguments, Ruff core |
| ✓ [scripts/performance.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/scripts/performance.py) | 198 | Python AST, shell arguments, Ruff core |
| ✓ [scripts/portable-smoke.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/scripts/portable-smoke.py) | 343 | Python AST, shell arguments, Ruff core |
| ✓ [scripts/terminal-parity.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/scripts/terminal-parity.py) | 68 | Python AST, shell arguments, Ruff core |
| ✓ [scripts/update-ci-actions.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/scripts/update-ci-actions.py) | 196 | Python AST, shell arguments, Ruff core |

</details>

<details>
<summary>tests · 166 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [tests/alternate_picker_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/alternate_picker_spec.lua) | 117 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/barrier_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/barrier_spec.lua) | 52 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/behavior_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/behavior_spec.lua) | 865 | diff review, Lua syntax, Luacheck, StyLua |
| ✓ [tests/bigfile_lsp_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/bigfile_lsp_spec.lua) | 84 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/bigfile_recovery_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/bigfile_recovery_spec.lua) | 250 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/bigfile_reread_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/bigfile_reread_spec.lua) | 69 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/bootstrap_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/bootstrap_spec.lua) | 261 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/breakpoint_lifecycle_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/breakpoint_lifecycle_spec.lua) | 290 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/breakpoint_workspace_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/breakpoint_workspace_spec.lua) | 70 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/buffer_lifecycle_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/buffer_lifecycle_spec.lua) | 222 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/buffer_menu_pin_focus_b05_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/buffer_menu_pin_focus_b05_spec.lua) | 52 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/buffer_menu_split_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/buffer_menu_split_spec.lua) | 250 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/bufferline_boundary_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/bufferline_boundary_spec.lua) | 101 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/bufferline_diagnostics_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/bufferline_diagnostics_spec.lua) | 97 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/child_init.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/child_init.lua) | 9 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/ci_actions_test.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/ci_actions_test.py) | 186 | Python AST, shell arguments, Ruff core |
| ✓ [tests/completion_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/completion_spec.lua) | 83 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/config_runtime_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/config_runtime_spec.lua) | 66 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/config_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/config_spec.lua) | 158 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/context_help_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/context_help_spec.lua) | 143 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/dap_breakpoint_edit_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/dap_breakpoint_edit_spec.lua) | 78 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/dap_breakpoint_list_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/dap_breakpoint_list_spec.lua) | 88 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/dap_close_ownership_b08_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/dap_close_ownership_b08_spec.lua) | 65 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/dap_launch_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/dap_launch_spec.lua) | 538 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/dap_python_adapter_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/dap_python_adapter_spec.lua) | 59 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/dap_sidebar_width_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/dap_sidebar_width_spec.lua) | 507 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/dap_ui_lifecycle_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/dap_ui_lifecycle_spec.lua) | 245 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/dap_windows_adapters_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/dap_windows_adapters_spec.lua) | 102 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/dap_workspace_keys_b08_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/dap_workspace_keys_b08_spec.lua) | 36 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/debug_activation_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/debug_activation_spec.lua) | 92 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/debug_first_launch_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/debug_first_launch_spec.lua) | 191 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/debug_policy_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/debug_policy_spec.lua) | 340 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/debug_source_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/debug_source_spec.lua) | 5 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/dependency_audit_test.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/dependency_audit_test.py) | 153 | Python AST, shell arguments, Ruff core |
| ✓ [tests/diagnostic_display_b05_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/diagnostic_display_b05_spec.lua) | 24 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/diagnostic_redaction_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/diagnostic_redaction_spec.lua) | 256 | diff review, Lua syntax, Luacheck, StyLua |
| ✓ [tests/diagnostic_share_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/diagnostic_share_spec.lua) | 331 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/diagnostic_tail_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/diagnostic_tail_spec.lua) | 216 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/directory_launch_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/directory_launch_spec.lua) | 239 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/docs_guard_test.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/docs_guard_test.py) | 180 | Python AST, shell arguments, Ruff core |
| ✓ [tests/editing_policy_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/editing_policy_spec.lua) | 301 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/embedded_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/embedded_spec.lua) | 37 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/escape_float_lifecycle_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/escape_float_lifecycle_spec.lua) | 68 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/explorer_directory_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/explorer_directory_spec.lua) | 200 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/explorer_origin_b06_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/explorer_origin_b06_spec.lua) | 40 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/explorer_render_history_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/explorer_render_history_spec.lua) | 63 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/explorer_toggle_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/explorer_toggle_spec.lua) | 220 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/feature_help_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/feature_help_spec.lua) | 108 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/filesystem_roots_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/filesystem_roots_spec.lua) | 207 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/finder_literal_root_b06_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/finder_literal_root_b06_spec.lua) | 71 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/flash_review_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/flash_review_spec.lua) | 199 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fold_interaction_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fold_interaction_spec.lua) | 131 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fold_provider_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fold_provider_spec.lua) | 74 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fold_session_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fold_session_spec.lua) | 29 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fold_split_write_b04_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fold_split_write_b04_spec.lua) | 34 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fold_view_freshness_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fold_view_freshness_spec.lua) | 109 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/format_info_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/format_info_spec.lua) | 434 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/format_on_save_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/format_on_save_spec.lua) | 119 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/git_review_async_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/git_review_async_spec.lua) | 116 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/git_review_handoff_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/git_review_handoff_spec.lua) | 95 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/git_review_keys_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/git_review_keys_spec.lua) | 324 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/git_review_session_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/git_review_session_spec.lua) | 122 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/git_review_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/git_review_spec.lua) | 579 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/guide_links_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/guide_links_spec.lua) | 44 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/guide_selection_b05_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/guide_selection_b05_spec.lua) | 24 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/health_paths_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/health_paths_spec.lua) | 85 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/health_probes_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/health_probes_spec.lua) | 86 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/health_profile_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/health_profile_spec.lua) | 27 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/health_reminder_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/health_reminder_spec.lua) | 279 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/health_tool_intent_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/health_tool_intent_spec.lua) | 245 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/help_navigation_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/help_navigation_spec.lua) | 159 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/history_literal_paths_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/history_literal_paths_spec.lua) | 173 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/hooks_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/hooks_spec.lua) | 152 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/images_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/images_spec.lua) | 556 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/indent_mappings_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/indent_mappings_spec.lua) | 78 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/jumplist_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/jumplist_spec.lua) | 215 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/keymap_picker_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/keymap_picker_spec.lua) | 358 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/lazy_bootstrap_b03_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/lazy_bootstrap_b03_spec.lua) | 28 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/lock_upgrade_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/lock_upgrade_spec.lua) | 21 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/lsp_format_cancel_b07_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/lsp_format_cancel_b07_spec.lua) | 60 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/lsp_format_race_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/lsp_format_race_spec.lua) | 420 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/lsp_initialization_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/lsp_initialization_spec.lua) | 27 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/lsp_lifecycle_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/lsp_lifecycle_spec.lua) | 424 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/markdown_review_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/markdown_review_spec.lua) | 48 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/mason_cold_build_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/mason_cold_build_spec.lua) | 61 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/mason_installer_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/mason_installer_spec.lua) | 343 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/minimal_init.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/minimal_init.lua) | 67 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/native_snippets_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/native_snippets_spec.lua) | 203 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/navigation_paths_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/navigation_paths_spec.lua) | 101 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/navigation_shortcuts_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/navigation_shortcuts_spec.lua) | 159 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/neogen_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/neogen_spec.lua) | 87 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/node_requirements_test.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/node_requirements_test.py) | 211 | Python AST, shell arguments, Ruff core |
| ✓ [tests/node_runtime_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/node_runtime_spec.lua) | 355 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/offline_mode_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/offline_mode_spec.lua) | 92 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/offline_seed_test.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/offline_seed_test.py) | 1550 | Python AST, shell arguments, Ruff core |
| ✓ [tests/parser_reload_b04_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/parser_reload_b04_spec.lua) | 98 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/performance_test.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/performance_test.py) | 104 | Python AST, shell arguments, Ruff core |
| ✓ [tests/picker_help_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/picker_help_spec.lua) | 788 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/plenary_filesystem_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/plenary_filesystem_spec.lua) | 64 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/plugin_revisions.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/plugin_revisions.lua) | 64 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/plugin_spec_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/plugin_spec_spec.lua) | 101 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/prose_undo_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/prose_undo_spec.lua) | 42 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/resume_search_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/resume_search_spec.lua) | 146 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/retention_policy_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/retention_policy_spec.lua) | 67 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/ruff_initialization_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/ruff_initialization_spec.lua) | 77 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/run.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/run.lua) | 114 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/run_scoper.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/run_scoper.lua) | 16 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/scoped_buffer_close_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/scoped_buffer_close_spec.lua) | 185 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/scoped_options_b03_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/scoped_options_b03_spec.lua) | 33 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/scoper_checkout.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/scoper_checkout.lua) | 52 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/scoper_explorer_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/scoper_explorer_spec.lua) | 666 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/scoper_plugin_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/scoper_plugin_spec.lua) | 67 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/scoper_project_switch_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/scoper_project_switch_spec.lua) | 87 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/scoper_telescope_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/scoper_telescope_spec.lua) | 126 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/scrollbar_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/scrollbar_spec.lua) | 529 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/search_file_navigation_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/search_file_navigation_spec.lua) | 53 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/search_literal_paths_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/search_literal_paths_spec.lua) | 61 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/search_policy_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/search_policy_spec.lua) | 489 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/search_scope_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/search_scope_spec.lua) | 110 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/selector_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/selector_spec.lua) | 52 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/session_atomic_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/session_atomic_spec.lua) | 616 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/session_dap_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/session_dap_spec.lua) | 77 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/session_debug_owner_b09_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/session_debug_owner_b09_spec.lua) | 64 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/session_delete_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/session_delete_spec.lua) | 505 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/session_draft_b09_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/session_draft_b09_spec.lua) | 66 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/session_explorer_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/session_explorer_spec.lua) | 264 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/session_filetype_rescue_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/session_filetype_rescue_spec.lua) | 60 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/session_nested_restore_b09_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/session_nested_restore_b09_spec.lua) | 78 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/session_restore_edits_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/session_restore_edits_spec.lua) | 111 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/session_scope_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/session_scope_spec.lua) | 287 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/session_ui_visibility_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/session_ui_visibility_spec.lua) | 234 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/settings_inspection_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/settings_inspection_spec.lua) | 329 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/settings_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/settings_spec.lua) | 346 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/settings_startup_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/settings_startup_spec.lua) | 49 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/statusline_width_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/statusline_width_spec.lua) | 78 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/swap_cleanup_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/swap_cleanup_spec.lua) | 314 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/swap_collision_b09_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/swap_collision_b09_spec.lua) | 126 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/swap_directory_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/swap_directory_spec.lua) | 206 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/swap_ownership_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/swap_ownership_spec.lua) | 148 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/swap_scan_b09_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/swap_scan_b09_spec.lua) | 94 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/terminal_literal_cwd_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/terminal_literal_cwd_spec.lua) | 240 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/terminal_policy_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/terminal_policy_spec.lua) | 252 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/terminal_window_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/terminal_window_spec.lua) | 24 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/test_dependency_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/test_dependency_spec.lua) | 208 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/test_runner_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/test_runner_spec.lua) | 188 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/todo_comments_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/todo_comments_spec.lua) | 192 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/todo_paths_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/todo_paths_spec.lua) | 104 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/tool_intent_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/tool_intent_spec.lua) | 436 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/tooling_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/tooling_spec.lua) | 652 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/transient_close_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/transient_close_spec.lua) | 93 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/treesitter_context_bigfile_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/treesitter_context_bigfile_spec.lua) | 95 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/treesitter_install_alias_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/treesitter_install_alias_spec.lua) | 186 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/treesitter_install_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/treesitter_install_spec.lua) | 248 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/trouble_buffers_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/trouble_buffers_spec.lua) | 126 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/trouble_fallback_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/trouble_fallback_spec.lua) | 68 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/trouble_lifecycle_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/trouble_lifecycle_spec.lua) | 180 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/trouble_navigation_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/trouble_navigation_spec.lua) | 75 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/trouble_paths_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/trouble_paths_spec.lua) | 180 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/ui_policy_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/ui_policy_spec.lua) | 244 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/undo_browser_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/undo_browser_spec.lua) | 122 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/view_janitor_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/view_janitor_spec.lua) | 183 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/which_key_layout_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/which_key_layout_spec.lua) | 44 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/workflow_guides_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/workflow_guides_spec.lua) | 196 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/workspace_info_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/workspace_info_spec.lua) | 315 | diff review, Lua syntax, Luacheck, StyLua |
| ✓ [tests/workspace_search_roots_b18_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/workspace_search_roots_b18_spec.lua) | 115 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/zoom_layout_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/zoom_layout_spec.lua) | 99 | Lua syntax, Luacheck, StyLua |

</details>

<details>
<summary>tests/fixtures · 33 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [tests/fixtures/barrier.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/barrier.lua) | 42 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/check_docs_layout_spec.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/check_docs_layout_spec.lua) | 43 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/clangd_scope.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/clangd_scope.lua) | 95 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/debug_source.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/debug_source.lua) | 99 | diff review, Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/drain.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/drain.lua) | 14 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/embedded.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/embedded.lua) | 68 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/fold_session.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/fold_session.lua) | 125 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/git_review_paths.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/git_review_paths.lua) | 76 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/git_review_repo.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/git_review_repo.lua) | 80 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/git_review_session.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/git_review_session.lua) | 268 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/health_profile.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/health_profile.lua) | 41 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/health_registry.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/health_registry.lua) | 148 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/image_open.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/image_open.lua) | 51 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/large_file_recovery.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/large_file_recovery.lua) | 120 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/lock_upgrade.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/lock_upgrade.lua) | 90 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/lsp_initialization.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/lsp_initialization.lua) | 96 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/lsp_initialize.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/lsp_initialize.lua) | 25 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/mason_clangd.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/mason_clangd.lua) | 199 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/mason_specs.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/mason_specs.lua) | 11 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/session_exit.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/session_exit.lua) | 65 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/session_restart.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/session_restart.lua) | 125 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/session_scope.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/session_scope.lua) | 60 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/session_transition.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/session_transition.lua) | 100 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/settings_startup.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/settings_startup.lua) | 32 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/swap_ownership.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/swap_ownership.lua) | 205 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/terminal_child.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/terminal_child.lua) | 16 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/terminal_window.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/terminal_window.lua) | 26 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/trouble_columns.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/trouble_columns.lua) | 51 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/trouble_references.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/trouble_references.lua) | 113 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/window_context.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/window_context.lua) | 88 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/windows_dap_spawn.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/windows_dap_spawn.lua) | 146 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/windows_debug_lifecycle.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/windows_debug_lifecycle.lua) | 44 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/windows_debug_setup.ps1](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/fixtures/windows_debug_setup.ps1) | 29 | Baseline scans |

</details>

<details>
<summary>tests/manual · 10 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [tests/manual/benchmark.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/manual/benchmark.lua) | 290 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/manual/bufferline_compare.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/manual/bufferline_compare.lua) | 172 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/manual/large_file_recovery.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/manual/large_file_recovery.lua) | 92 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/manual/portable_smoke.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/manual/portable_smoke.lua) | 513 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/manual/scoper_explorer.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/manual/scoper_explorer.lua) | 133 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/manual/scoper_worktrees.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/manual/scoper_worktrees.lua) | 160 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/manual/seed_roundtrip.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/manual/seed_roundtrip.lua) | 51 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/manual/seed_roundtrip.py](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/manual/seed_roundtrip.py) | 234 | Python AST, shell arguments, Ruff core |
| ✓ [tests/manual/telescope_sorters.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/manual/telescope_sorters.lua) | 89 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/manual/terminal_parity.lua](https://github.com/abhi-k9/nvim-config/blob/cec5ccbc653692faace21bd622ebca0f7d21c7a8/tests/manual/terminal_parity.lua) | 286 | Lua syntax, Luacheck, StyLua |

</details>

### nvim-dap-ui · 86 files

<details>
<summary>.github · 2 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [.github/FUNDING.yml](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/.github/FUNDING.yml) | 3 | YAML |
| ✓ [.github/workflows/workflow.yaml](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/.github/workflows/workflow.yaml) | 89 | YAML, actionlint |

</details>

<details>
<summary>Top level · 7 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [.editorconfig](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/.editorconfig) | 90 | Baseline scans |
| ✓ [.gitignore](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/.gitignore) | 3 | Baseline scans |
| ✓ [CONTRIBUTING.md](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/CONTRIBUTING.md) | 233 | diff review, links, anchors |
| ✓ [Dockerfile](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/Dockerfile) | 16 | diff review |
| ✓ [LICENCE.md](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/LICENCE.md) | 21 | links, anchors |
| ✓ [README.md](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/README.md) | 397 | diff review, links, anchors |
| ✓ [stylua.toml](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/stylua.toml) | 5 | TOML |

</details>

<details>
<summary>doc · 1 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [doc/nvim-dap-ui.txt](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/doc/nvim-dap-ui.txt) | 547 | diff review |

</details>

<details>
<summary>lua · 38 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [lua/dapui/breakpoint_store.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/breakpoint_store.lua) | 134 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/client/dap_types.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/client/dap_types.lua) | 15 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/client/init.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/client/init.lua) | 291 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/client/lib.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/client/lib.lua) | 113 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/client/types.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/client/types.lua) | 1657 | diff review, Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/client/variables.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/client/variables.lua) | 160 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/components/breakpoints.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/components/breakpoints.lua) | 362 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/components/frames.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/components/frames.lua) | 79 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/components/hover.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/components/hover.lua) | 140 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/components/scopes.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/components/scopes.lua) | 220 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/components/threads.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/components/threads.lua) | 134 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/components/variables.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/components/variables.lua) | 220 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/components/watches.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/components/watches.lua) | 290 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/config/highlights.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/config/highlights.lua) | 79 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/config/init.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/config/init.lua) | 325 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/controls.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/controls.lua) | 156 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/elements/breakpoints.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/elements/breakpoints.lua) | 46 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/elements/console.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/elements/console.lua) | 69 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/elements/hover.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/elements/hover.lua) | 38 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/elements/repl.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/elements/repl.lua) | 48 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/elements/scopes.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/elements/scopes.lua) | 38 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/elements/stacks.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/elements/stacks.lua) | 26 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/elements/watches.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/elements/watches.lua) | 111 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/health.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/health.lua) | 59 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/init.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/init.lua) | 462 | diff review, Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/project_store.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/project_store.lua) | 123 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/render/canvas.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/render/canvas.lua) | 423 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/render/init.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/render/init.lua) | 30 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/render/line_hover.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/render/line_hover.lua) | 135 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/source.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/source.lua) | 95 | diff review, Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/tests/init.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/tests/init.lua) | 13 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/tests/mocks.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/tests/mocks.lua) | 136 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/tests/util.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/tests/util.lua) | 50 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/util.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/util.lua) | 372 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/watch_store.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/watch_store.lua) | 63 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/windows/float.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/windows/float.lua) | 134 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/windows/init.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/windows/init.lua) | 313 | Lua imports, Lua syntax, StyLua |
| ✓ [lua/dapui/windows/layout.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/lua/dapui/windows/layout.lua) | 224 | Lua imports, Lua syntax, StyLua |

</details>

<details>
<summary>scripts · 7 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [scripts/docgen](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/scripts/docgen) | 8 | diff review, ShellCheck |
| ✓ [scripts/gendocs.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/scripts/gendocs.lua) | 262 | Lua syntax |
| ✓ [scripts/generate_types](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/scripts/generate_types) | 374 | diff review, Python AST, shell arguments, Ruff core |
| ✓ [scripts/profile-render.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/scripts/profile-render.lua) | 108 | Lua syntax |
| ✓ [scripts/smoke-debugpy.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/scripts/smoke-debugpy.lua) | 101 | Lua syntax |
| ✓ [scripts/style](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/scripts/style) | 4 | ShellCheck |
| ✓ [scripts/test](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/scripts/test) | 30 | ShellCheck |

</details>

<details>
<summary>tests · 31 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [tests/init.vim](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/init.vim) | 9 | Baseline scans |
| ✓ [tests/run.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/run.lua) | 29 | Lua syntax, StyLua |
| ✓ [tests/test_generate_types.py](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/test_generate_types.py) | 55 | diff review, Python AST, shell arguments, Ruff core |
| ✓ [tests/unit/breakpoint_ownership_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/breakpoint_ownership_spec.lua) | 200 | Lua syntax, StyLua |
| ✓ [tests/unit/breakpoint_store_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/breakpoint_store_spec.lua) | 67 | Lua syntax, StyLua |
| ✓ [tests/unit/client/init_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/client/init_spec.lua) | 236 | Lua syntax, StyLua |
| ✓ [tests/unit/client/source_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/client/source_spec.lua) | 194 | diff review, Lua syntax, StyLua |
| ✓ [tests/unit/config/init_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/config/init_spec.lua) | 60 | Lua syntax, StyLua |
| ✓ [tests/unit/controls_reopen_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/controls_reopen_spec.lua) | 99 | Lua syntax, StyLua |
| ✓ [tests/unit/controls_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/controls_spec.lua) | 178 | Lua syntax, StyLua |
| ✓ [tests/unit/elements/breakpoints_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/elements/breakpoints_spec.lua) | 204 | Lua syntax, StyLua |
| ✓ [tests/unit/elements/console_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/elements/console_spec.lua) | 75 | Lua syntax, StyLua |
| ✓ [tests/unit/elements/hover_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/elements/hover_spec.lua) | 111 | Lua syntax, StyLua |
| ✓ [tests/unit/elements/scopes_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/elements/scopes_spec.lua) | 174 | Lua syntax, StyLua |
| ✓ [tests/unit/elements/stack_requests_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/elements/stack_requests_spec.lua) | 116 | Lua syntax, StyLua |
| ✓ [tests/unit/elements/stacks_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/elements/stacks_spec.lua) | 170 | Lua syntax, StyLua |
| ✓ [tests/unit/elements/watches_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/elements/watches_spec.lua) | 133 | Lua syntax, StyLua |
| ✓ [tests/unit/eval_selection_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/eval_selection_spec.lua) | 99 | Lua syntax, StyLua |
| ✓ [tests/unit/project_store_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/project_store_spec.lua) | 196 | Lua syntax, StyLua |
| ✓ [tests/unit/render/actions_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/render/actions_spec.lua) | 83 | Lua syntax, StyLua |
| ✓ [tests/unit/render/prompt_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/render/prompt_spec.lua) | 89 | Lua syntax, StyLua |
| ✓ [tests/unit/scope_sessions_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/scope_sessions_spec.lua) | 278 | Lua syntax, StyLua |
| ✓ [tests/unit/sessions_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/sessions_spec.lua) | 33 | Lua syntax, StyLua |
| ✓ [tests/unit/setup_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/setup_spec.lua) | 46 | Lua syntax, StyLua |
| ✓ [tests/unit/test_runner_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/test_runner_spec.lua) | 144 | Lua syntax, StyLua |
| ✓ [tests/unit/ui_lifecycle_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/ui_lifecycle_spec.lua) | 256 | Lua syntax, StyLua |
| ✓ [tests/unit/util_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/util_spec.lua) | 115 | Lua syntax, StyLua |
| ✓ [tests/unit/variable_pages_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/variable_pages_spec.lua) | 194 | Lua syntax, StyLua |
| ✓ [tests/unit/watch_workflows_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/watch_workflows_spec.lua) | 155 | Lua syntax, StyLua |
| ✓ [tests/unit/windows/float_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/windows/float_spec.lua) | 139 | Lua syntax, StyLua |
| ✓ [tests/unit/windows/layout_spec.lua](https://github.com/abhi-k9/nvim-dap-ui/blob/7acc4245973c6ac62a5968b52574bed38cf443e4/tests/unit/windows/layout_spec.lua) | 110 | Lua syntax, StyLua |

</details>

### nvim-dap-virtual-text · 34 files

<details>
<summary>.github · 2 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [.github/dependabot.yml](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/.github/dependabot.yml) | 12 | YAML |
| ✓ [.github/workflows/regressions.yml](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/.github/workflows/regressions.yml) | 48 | YAML, actionlint |

</details>

<details>
<summary>Top level · 6 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [.gitignore](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/.gitignore) | 4 | Baseline scans |
| ✓ [.luacheckrc](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/.luacheckrc) | 12 | Lua syntax |
| ✓ [.stylua.toml](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/.stylua.toml) | 4 | TOML |
| ✓ [CONTRIBUTING.md](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/CONTRIBUTING.md) | 108 | diff review, links, anchors |
| ✓ [LICENSE.txt](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/LICENSE.txt) | 674 | Baseline scans |
| ✓ [README.md](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/README.md) | 94 | links, anchors |

</details>

<details>
<summary>doc · 1 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [doc/nvim-dap-virtual-text.txt](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/doc/nvim-dap-virtual-text.txt) | 199 | Baseline scans |

</details>

<details>
<summary>lua · 9 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [lua/nvim-dap-virtual-text.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/lua/nvim-dap-virtual-text.lua) | 96 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/nvim-dap-virtual-text/config.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/lua/nvim-dap-virtual-text/config.lua) | 113 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/nvim-dap-virtual-text/health.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/lua/nvim-dap-virtual-text/health.lua) | 66 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/nvim-dap-virtual-text/listeners.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/lua/nvim-dap-virtual-text/listeners.lua) | 191 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/nvim-dap-virtual-text/members.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/lua/nvim-dap-virtual-text/members.lua) | 165 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/nvim-dap-virtual-text/renderer.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/lua/nvim-dap-virtual-text/renderer.lua) | 313 | diff review, Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/nvim-dap-virtual-text/scopes.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/lua/nvim-dap-virtual-text/scopes.lua) | 295 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/nvim-dap-virtual-text/session.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/lua/nvim-dap-virtual-text/session.lua) | 300 | Lua imports, Lua syntax, Luacheck, StyLua |
| ✓ [lua/nvim-dap-virtual-text/source.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/lua/nvim-dap-virtual-text/source.lua) | 186 | diff review, Lua imports, Lua syntax, Luacheck, StyLua |

</details>

<details>
<summary>scripts · 4 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [scripts/check-types.sh](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/scripts/check-types.sh) | 18 | ShellCheck |
| ✓ [scripts/install-test-deps.sh](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/scripts/install-test-deps.sh) | 87 | ShellCheck |
| ✓ [scripts/style-check.sh](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/scripts/style-check.sh) | 5 | ShellCheck |
| ✓ [scripts/test.sh](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/scripts/test.sh) | 38 | ShellCheck |

</details>

<details>
<summary>tests · 12 files</summary>

| File | Lines | Additional checks |
|---|---:|---|
| ✓ [tests/annotations.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/tests/annotations.lua) | 154 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/cpp_shadowing.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/tests/cpp_shadowing.lua) | 50 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/debugpy.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/tests/debugpy.lua) | 60 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/fixtures/stepping.py](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/tests/fixtures/stepping.py) | 13 | Python AST, shell arguments, Ruff core |
| ✓ [tests/lifecycle.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/tests/lifecycle.lua) | 192 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/listeners.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/tests/listeners.lua) | 334 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/members.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/tests/members.lua) | 130 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/refresh_benchmark.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/tests/refresh_benchmark.lua) | 198 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/rendering.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/tests/rendering.lua) | 149 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/scope_lookup.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/tests/scope_lookup.lua) | 48 | Lua syntax, Luacheck, StyLua |
| ✓ [tests/source.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/tests/source.lua) | 155 | diff review, Lua syntax, Luacheck, StyLua |
| ✓ [tests/source_benchmark.lua](https://github.com/abhi-k9/nvim-dap-virtual-text/blob/e9befd3b53776f937f0501199d05bf14c5ebc0ab/tests/source_benchmark.lua) | 49 | Lua syntax, Luacheck, StyLua |

</details>
