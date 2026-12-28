# Manual seed for an existing profile

An **offline seed** holds plugins, Mason tools and Tree-sitter parsers.
Use this route for custom lists or a standard Neovim layout. Transfer
the matching config separately, including the same `lazy-lock.json`.
The [seed installer](../../scripts/offline-seed.py) uses only Python 3.8+
and its standard library. Substitute `py -3` for `python3` on Windows.

For a separate ready-to-run installation, [use a kit](offline-install.md).
For a manual transfer, work through [build](#build-a-manual-seed-online),
[install](#install-a-manual-seed-offline) and verification below.
For an existing seed, see [update](#keeping-a-seed-current) or
[rollback](#roll-back-a-seed).

## What the offline machine needs

- Neovim 0.13.0 or newer, ideally the version recorded in the seed manifest.
- The config zip **and** a seed built for the **same OS and CPU**. Mason's
  tools and the compiled parsers and plugin binaries (blink.cmp's matcher,
  telescope-fzf-native) are native code. A Windows seed doesn't work on
  Linux or macOS, and an x64 seed doesn't work on arm64.
  The platform check compares the OS and CPU. Native tools can also depend
  on specific system libraries, C runtimes and Linux libc versions. Verify
  the tools on the destination machine.
- Python 3.8+ to run the installer. Mason's PyPI tools (`debugpy`,
  `clang-format`) run in their own virtual environments and need the
  **same major.minor Python** as the build machine (the installer says
  which). The installer points them at the local Python itself.
- `node` on PATH if using the selected Node-based tools: pyright, ts_ls, bashls,
  jsonls, yamlls, html, cssls, prettierd and the Bash debug adapter. Other language
  workflows still need their runtimes/toolchains (for example Rust's cargo/rustc).

The installer can unpack a finished seed without Git, curl, tar, the
tree-sitter CLI or a C compiler. Features such as Git review still need
their usual tools.

## Build a manual seed online

1. [ ] Follow the [first-time setup checklist](../getting-started/setup-reference.md#first-time-setup-checklist).
   Wait for plugins, Mason tools and parsers to finish installing before
   quitting Neovim. Compiling the `gitcommit` parser can take several minutes.
2. [ ] Check for missing tools from the config folder, usually
   `~/.config/nvim` or `%LOCALAPPDATA%\nvim` on Windows.

   ```sh
   python3 scripts/offline-seed.py check
   ```

   | Exit code | Next step |
   | --- | --- |
   | 0 | The check reports `complete`. Build the seed. |
   | 1 | Read each `missing` line. Use `:Lazy install` for plugins, `:MasonInstall PACKAGE` for servers (include any version pin), `:MasonToolsInstall` for selected non-server tools or `:TSInstall LANG` for parsers. Wait for completion, quit and check again. |
   | 2 | The check failed. Verify that `nvim` is on PATH, runs without errors and produces a report within five minutes. |

   Run this only from a trusted config. The check loads its `init.lua` and
   local settings with the selected data directory. It ignores shell startup
   overrides and Scoper overrides, disables ShaDa and uses temporary state,
   cache and log paths. It also isolates `XDG_CONFIG_DIRS` and `XDG_DATA_DIRS`
   so plugins from another installation cannot satisfy the check.

   The check reads server aliases from the local Mason registry and uses
   built-in names for the default servers. It does not start the LSP bridge
   to discover package names. Refresh stale metadata with `:MasonUpdate`
   on the build machine before checking a custom server.
   An external executable reported by `:checkhealth config` stays on that
   machine. Each enabled Mason requirement must be present in the seed
   with a valid receipt, recorded files and any requested version. Check
   that declared launchers are recorded and executable on the source system.
   `:MasonToolsInstall` handles the non-server list. For a missing server
   use the package name and pin shown in the health report.
3. [ ] Build the archive in a private transfer directory. This example uses
   `transfer` beside the config folder. In PowerShell or Command Prompt
   on Windows use `py -3 scripts/offline-seed.py build --out-dir ../transfer`.

   ```sh
   python3 scripts/offline-seed.py build --out-dir ../transfer
   ```

   Wait for `Done` and a SHA-256 digest. Check for both output files.
   It writes `nvim-offline-seed_<os>-<arch>_lock-<hash>.zip` on Windows and
   `….tar.gz` on Linux and macOS. The tar.gz keeps executable bits and
   Mason's symlinks. For Treesitter's bundled queries, tar archives link to the
   matching plugin by relative path. A site-only tar seed therefore needs the
   same plugin on the destination. ZIP archives copy the query files. When
   updating a ZIP-seeded parser online, use `:TSUninstall <lang>` followed by
   `:TSInstall <lang>` if the installer cannot replace the copied query directory.
   `<hash>` is the start of `lazy-lock.json`'s SHA-256,
   so you can tell which config a seed belongs to. Expect around 450 MB.
   Next to it, `<seed>.sha256` holds the seed's SHA-256 (`sha256sum`
   format), which `build` also prints.

   `build` runs the same check as step 2 and stops if it finds gaps or
   can't run. A plugin seed needs unique names in `lazy-lock.json`, each
   naming one directory with a full 40-digit hexadecimal commit. Even
   `--allow-mismatch` requires valid pins. If the lock changes during the
   check or build, finish the update, restore the matching plugins and
   rebuild. With Git on PATH, the builder also checks each plugin against
   `lazy-lock.json` and stops on staged or unstaged changes to tracked files.
   Save local edits before running `:Lazy restore` and build from clean checkouts.
   Without Git, the builder warns and skips revision and tracked-file checks.

   **Keep the seed private.** Build from clean, standalone plugin clones.
   The builder omits Git hooks, reflogs and temporary fetch records. It
   rejects common private settings such as a local Git identity, HTTP
   authorization headers and credentials in HTTPS remotes. A revision
   override cannot bypass this check. Use a fresh profile if it fails.

   Untracked files, Git objects, remote URLs and native builds can still
   contain private data. Review these before transfer. ZIP builds refuse
   file links outside the selected trees and unexpected directory links or
   junctions. Check the reported path before retrying. Leave user data in
   place and build from an ordinary directory.

   It re-reads the finished archive with the installer's entry rules
   before publishing it. Platform/lockfile checks, free space and Python repair
   on the destination remain separate installation requirements.

   See [build options](#build-options) for partial seeds or another data folder.

Copy the [config ZIP and its checksum](release-archives.md#verify-the-download)
plus the seed **and its `.sha256` file** to the offline machine. For an
unreleased revision, [package the tested commit](../development/testing.md#package-a-release).
A seed is executable code (plugins, Mason binaries, parsers), so
treat it like an installer. The `.sha256` file catches a damaged copy, but
someone who can swap the seed can swap that file too. If the seed passes
through hands or storage you don't control, write the hash down on the build
machine and pass it with `--sha256` on the offline one.

## Install a manual seed offline

1. [ ] [Verify and install the config ZIP](release-archives.md#install-from-a-zip).
   Confirm `init.lua` and the matching `lazy-lock.json` are directly in
   the selected config folder. Stop before launching Neovim.
2. [ ] In the shell for the intended profile, run
   `nvim --headless -u NONE -i NONE -c "echo stdpath('config')" -c qa`.
   This prints the config directory without starting the plugin manager.
   Change to that exact directory in your shell. Its copy of the installer
   selects the matching data folder, including for a side-by-side profile
   such as `nvim-new`. Substitute your seed's path in the command below.

   ```sh
   python3 ./scripts/offline-seed.py install "../transfer/nvim-offline-seed_linux-x64_lock-60c75712.tar.gz"
   ```

   In PowerShell or Command Prompt on Windows, use the Windows ZIP.

   ```powershell
   py -3 .\scripts\offline-seed.py install "D:\transfer\nvim-offline-seed_windows-x64_lock-60c75712.zip"
   ```

   Expect `Checksum OK`, the intended data directory and a final `Done`.
   If the installer reports incomplete repairs, keep the backup. See
   [install options](#install-options) for existing packages and
   [installer checks](#installer-checks) for a failed step.

3. [ ] Enable offline mode **before starting Neovim** in the installed config.
   If you use `local.json`, set `"nvim_offline": true` inside `"globals"`.
   Creating `local.lua` would shadow that JSON file. With an existing
   `local.lua`, add `nvim_offline = true` to `globals`. For a new profile
   with neither file, create `local.lua` with this line.

   ```lua
   return { globals = { nvim_offline = true } }
   ```

4. [ ] **Verify the installed files.** From the same config folder, run
   `python3 scripts/offline-seed.py check` (`py -3 scripts/offline-seed.py check`
   on Windows). For a full seed, expect `complete` and the intended data
   path. For a partial seed, compare each missing item with what you left
   out. For a standalone kit use [kit verification](offline-install.md#update-check-or-undo)
   instead, because its launcher sets separate paths.
5. [ ] **Verify startup.** Start `nvim`. Run `:checkhealth config` and look for
   `Offline mode is active`. If missing, check which settings file loaded
   with `:ConfigValidate`. Inspect the plugins in `:Lazy` and packages in
   `:Mason`. Try the tools you need in a project before deleting backups.

The data folder is `stdpath('data')`:

| OS | Data folder |
|----|-------------|
| Windows | `%LOCALAPPDATA%\nvim-data\` |
| Linux | `~/.local/share/nvim/` |
| macOS | `~/.local/share/nvim/` |

`XDG_DATA_HOME` changes the base directory. The script derives the app name from
its installed config folder (`nvim`, or `nvim-new` for a side-by-side install),
rather than using the shell's `NVIM_APPNAME` override. Run the copy installed in
the matching config directory; `--data-dir` can explicitly choose another data
path. Completeness checks still require its final folder name to match that app's
Neovim data-directory name (`nvim` on POSIX, `nvim-data` on Windows).
The installer also writes `offline-seed-manifest.json` there: build date,
platform, Neovim version, config commit, and the lockfile's plugin commits and package
list.

## Keeping a seed current

For the [Lazy cleanup fix](maintenance.md#before-cleaning-plugins), include
the new manager in the seed. Offline startup uses the installed copy.
Before a forced seed install, save local checkouts outside `lazy/`.
The installer replaces the whole plugin directory, including personal
projects that Lazy itself would preserve.

Refresh the locked plugin tree when upgrading. Include `mini.splitjoin`
for `gS` and the pinned Neoscroll fork for full pages. Both are Lua plugins
and require no separate native build. Verify `:ConfigHelp mini.splitjoin`
and `:checkhealth neoscroll` in the restored profile.

Rebuild after a change to `lazy-lock.json`, the Mason tool or server
lists, or the selected parsers. Include local overrides in your review.
Documentation or keymap changes alone do not require a new seed.
The archive name includes a lockfile hash to help you match the files.

When updating from bundled Scoper, use a seed containing `lazy/scoper-lua/`.
An older seed lacks the plugin even if you bypass the lockfile check. The
default database worker uses Neovim, so no Scoper executable is required.
After installation, run `:ScoperStatus` to check that the plugin loaded.
The seed excludes [personal scopes and build selections](state-files.md#scoper).

1. [ ] [Build a new seed](#build-a-manual-seed-online) on the connected computer.
2. [ ] On the destination, quit all editors in this profile and [back up](maintenance.md#before-moving-files)
   the config and data. [Install the matching config](release-archives.md#update-to-a-new-zip)
   without launching it.
3. [ ] Repeat the [seed install](#install-a-manual-seed-offline) with `--force`
   to replace the included parts. Keep the `offline-seed-backup-*` folder
   until you have checked the plugins, tools and parsers.
4. [ ] Confirm the final check reports the intended data folder. In
   `:checkhealth config` check for offline mode and any new tool errors.
   If something fails,
   [roll back the seed](#roll-back-a-seed).

### Uninstall a manually seeded profile

Follow the [profile uninstall guide](maintenance.md#uninstall). Preserve any
backups inside the data folder first. `kit.py` manages standalone kits only.

## What still needs the network

Use the connected machine for `:Lazy restore`, Mason installs and updates,
`:TSInstall` and `:TSUpdate`. Restoring a missing commit can require a
download. Offline mode skips automatic updates. Explicit commands and
external tools can still request network access.

For a routine seed refresh, keep the config and lockfile together.
`:Lazy update` can change the pins and `:Lazy sync` also removes unused
checkouts. See [deliberate plugin updates](../development/plugin-updates.md).

## Roll back a seed

Quit all editors using the destination data directory. Restore the matching
config and lockfile. If you kept the old seed, install it with `--force`.

For a manual rollback, list the archive you installed with
`python3 -m tarfile -l "seed.tar.gz"` or `python3 -m zipfile -l "seed.zip"`,
using the actual filename. Identify which of `lazy/`, `mason/` and `site/`
have entries, and locate the backup directory printed by that installation.
Move the new manifest and each **included** directory to an
unused holding directory outside the data folder. Move the entries from
that installation's backup back to their original names, including its
previous manifest if present. An entry with no previous copy stays absent.
For example, a `--only lazy` update replaces the plugin directory and manifest.
Keep Mason, parsers and unrelated state in place. Start Neovim with the
restored config and verify your tools before discarding the held copies.

## Build options

| Option | Effect |
|--------|--------|
| `--data-dir DIR` | Read another data folder than this config's `stdpath('data')` |
| `--only lazy,site` | Pack only some parts (`lazy`, `mason`, `site`) |
| `--allow-mismatch` | Warn and continue on completeness gaps, revision mismatches or tracked plugin edits. Missing locked plugin directories still fail |
| `--no-check` | Skip the Neovim-based completeness check |

## Install options

| Option | Effect |
|--------|--------|
| `--data-dir DIR` | Install into another data folder than this config's `stdpath('data')` |
| `--force` | Replace existing `lazy/`, `mason/`, `site/` (the old ones go to the backup folder) |
| `--sha256 HEX` | The hash to expect, from a source you trust (default: the `.sha256` file) |
| `--no-verify` | Skip the checksum comparison (for a seed you built yourself without one) |
| `--allow-lock-mismatch` | Install when the config lockfile differs, is missing or cannot be read. Plugins run at the seed’s commits. Restore the matching config and lockfile to reproduce the installation. |
| `--allow-platform-mismatch` | Install a seed built for another OS or CPU (its native tools won't run) |
| `--max-total-mb N`, `--max-file-mb N`, `--max-entries N` | Size limits (defaults 16384, 4096, 1000000; a real seed is about 1.3 GB unpacked, about 50,000 entries) |

## Installer checks

The installer stops at the first failure.

1. Compares the seed's SHA-256 with `--sha256`, or else with the
   `.sha256` file next to it. With neither, it stops.
2. Checks the seed was built for this OS and CPU, and from this config's
   `lazy-lock.json`. Manifest metadata is limited to 1 MiB before JSON
   decoding, independently of the archive's file-size limits.
3. Checks every entry before writing anything. Each one must sit under
   `lazy/`, `mason/` or `site/`, or be the manifest. These are refused:
   absolute, `..`, drive-letter or backslash paths; repeated/conflicting file
   paths; devices;
   links that point out of the seed (except the Python links inside Mason
   venvs, which step 6 re-points); entries written through a link; and
   seeds over the size limits or larger than the free disk space.
4. Unpacks into a new `.offline-seed-staging-*` folder inside the data
   folder. Install holds an empty `.offline-seed-lock` directory there through
   promotion and Python repair. Build uses the same lock in its output folder.
   Keep the build source idle and choose an output folder outside the trees
   being packed. If a process was killed, confirm it has exited and inspect
   staging and backups before removing the empty lock directory and retrying.
   In staging the installer redirects Mason's standard Bash and Windows
   command wrappers to the installed package. This lets CodeLLDB, debugpy,
   LuaLS and the Bash adapter start after the builder is gone. Check custom
   wrappers separately for references to the old directory.
5. Moves the manifest and each included data folder from staging into place. With
   `--force`, their previous contents are first moved to
   `offline-seed-backup-<date>-*/` in the data folder. This includes a
   link named `lazy`, so nothing is ever written through it. If a move
   fails (often because a running Neovim holds a file), it attempts to undo
   earlier moves. Without `--force`, the installer also refuses a destination
   that appears during extraction. If it reports `rollback incomplete`,
   inspect the listed paths and backup directory before retrying.
6. Re-points Mason's Python venvs at this machine's Python. On POSIX it also
   rebases recognized console-script launchers to the installed venv,
   including paths with spaces. On Windows it rebases recognized unsigned
   distlib `.exe` launchers, preserving their native stub and embedded script.
   An existing PE checksum is recalculated after relocation; signed images
   remain refused.
   New seeds record the builder venv path for exact relocation; older seeds
   need an unambiguous venv creation command in `pyvenv.cfg`. Signed, custom,
   ambiguous or oversized recognized Windows Python launchers are left intact
   and reported as incomplete. On POSIX, unsupported scripts can remain
   unchanged. Smoke-test the commands you need and reinstall unsupported
   packages at the final path. A failed launcher rewrite makes the installer
   exit with an error after moving the data into place. Keep the backup,
   check the reported path and permissions, then retry the install with
   `--force` or [roll back](#roll-back-a-seed).
