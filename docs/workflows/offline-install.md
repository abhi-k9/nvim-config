# Install Neovim without internet access

Build one **kit** on a connected computer, copy the folder to the offline
computer and run the installer there. It keeps everything in `nvim-offline`
under your home folder. You can keep using your regular Neovim alongside it.

**Match the destination.** Build a Windows x64 kit on Windows x64, a Linux
x64 kit on Linux x64 and an Apple silicon kit on macOS arm64. A matching
VM works too. The parsers and tools contain native code. Use compatible
system libraries, especially on Linux. You can switch shells between steps.

Already have a customized installation you want to copy? Use the
[manual seed instructions](#manual-seed-for-an-existing-profile) instead.

## 1. Build the kit on a connected computer

Pick one profile. Each includes the config and all locked plugins.

| Profile | What you get |
| --- | --- |
| `cpp` (default) | clangd, clang-format, CodeLLDB, cpptools and the C, C++, Doxygen, diff and Lua parsers |
| `core` | Basic editing and the parsers shipped with Neovim. No extra parsers or Mason tools |
| `full` | All the [configured language tools](../configuration/tooling-configuration.md) and parsers |

Install **Python 3.8+**, **Git**, **curl** and **Neovim 0.13+**. For
`cpp` and `full`, also install Python's venv and pip support, a C compiler,
tree-sitter CLI 0.26.1+, tar and unzip. For `full` use Node.js 24 LTS and npm.
Use the [platform setup recipes](../getting-started/setup-reference.md#per-platform-install-recipes)
for your OS. Allow several GB of free space. Use a short path on Windows.

Open a terminal and run these commands once, or use an existing clean checkout.

```sh
git clone https://github.com/abhi-k9/nvim-config.git
cd nvim-config
```

**Windows** in PowerShell or Command Prompt

```powershell
py -3 scripts/offline-kit.py build --profile cpp --out-dir ../kits
```

**macOS or Linux** in zsh, Bash, fish, sh, dash or PowerShell

```sh
python3 scripts/offline-kit.py build --profile cpp --out-dir ../kits
```

Use `python` if that is how you start Python 3. Change `cpp` to `core` or
`full` as needed. The builder uses an empty profile and the committed config.
It leaves your installed plugins, private settings and projects alone.

- **Include Neovim itself** by adding `--nvim-dir "../nvim-linux-x86_64"`
  to the build command. Substitute your extracted [Neovim release](https://github.com/neovim/neovim/releases)
  folder containing `bin` and `share`, such as `../nvim-win64` on Windows.
- **Skip Blink's native download** by adding `--lua`. Completion still works.
  Telescope also has a Lua fallback when the native sorter cannot be built.
- Wait for **Copy the entire folder**. The first build can take several minutes.
  Copy that entire named folder from `kits` to the destination. Preserve
  executable permissions when transferring a bundled runtime on macOS or
  Linux. Keep the dependency archive inside the folder compressed.

Use trusted storage. The installer checks the files against `SHA256SUMS` to
catch copying errors. Anyone who can replace the kit can also replace the
installer and the checksums. For untrusted transfers, authenticate the whole
transfer separately before running anything.

## 2. Install (on the offline machine)

Open the copied folder containing `kit.py` and `README.txt` in a terminal.
Check the Python version in `README.txt`. Use the same Python major and minor
for packaged Python tools. Install Neovim 0.13+ on PATH if the kit omits it.
For `full` bring a compatible Node runtime too. We recommend Node.js 24
LTS. Copied launchers use the destination PATH. Running them does not need
npm. Seed checks validate receipts, pins and links independently of runtime
support. Run `:checkhealth config` on the destination to compare Node with
the installed manifests. Missing metadata stays unknown without a download. For missing packages the offline report points to the seed guide. Rebuild the seed on the connected host.

| Shell | Install once | Start the offline editor from any directory |
| --- | --- | --- |
| Windows PowerShell | `py -3 kit.py install` | `& "$HOME\nvim-offline\nvim.cmd"` |
| Windows Command Prompt | `py -3 kit.py install` | `"%USERPROFILE%\nvim-offline\nvim.cmd"` |
| macOS or Linux, including zsh, Bash, fish, sh and dash | `python3 kit.py install` | `~/nvim-offline/nvim` |
| PowerShell on macOS or Linux | `python3 kit.py install` | `& "$HOME/nvim-offline/nvim"` |

PowerShell users can also run `./Install.ps1`. If script execution is
restricted, use the Python command above. No policy changes are needed.

**Want a different location?** Choose an existing folder you can write to.
Spaces and Unicode are fine. Avoid commas, bracket patterns like `[x]`,
and other [runtime path syntax](#if-something-goes-wrong).
For example, run `py -3 kit.py install --parent D:/Apps` on Windows or
`python3 kit.py install --parent /opt/editors` on Linux or macOS.
Start the `nvim.cmd` or `nvim` launcher in that folder's `nvim-offline`
directory. Add the same `--parent` option to the Python commands below.
The PowerShell shortcuts and `kit.py run` in the transfer folder use the
default location.

Look for **Verified**. You can now remove the transfer drive. Add a file
name to the start command to open it. Plain `nvim` still opens your usual
profile. The kit ignores `VIMINIT`, `EXINIT` and `NVIM_RPLUGIN_MANIFEST`
from the calling shell. Explicit tool and project overrides such as
`SCOPER_STATE_DIR` still apply. Unset it to keep scopes inside the kit.
Run `:checkhealth config` inside the offline editor. Install Git
locally for Git workflows and ripgrep for project searches. Compilers,
SDKs and project dependencies stay separate.

### Update, check or undo

Close the offline editor first. Run these commands in a transfer folder.
On Windows use `py -3` in place of `python3`. The PowerShell shortcuts do
the same thing.

| Goal | Command | PowerShell shortcut |
| --- | --- | --- |
| Check installed dependencies | `python3 kit.py verify` | `./Verify.ps1` |
| Install a newer kit or switch profiles | `python3 kit.py update` from the **new** folder | `./Update.ps1` |
| Restore the previous installation | `python3 kit.py rollback` | `./Rollback.ps1` |
| Finish recovery after an interruption | `python3 kit.py recover` | `./Recover.ps1` |
| Move the installation aside | `python3 kit.py uninstall` | `./Uninstall.ps1` |

For an update, pull the new config on the connected computer, repeat step 1
and copy the new kit. Choose another output directory if the name already
exists. Update replaces the config (including local edits), bundled runtime,
launcher and dependencies. It leaves sessions, breakpoints, scopes and undo
files in place. Keep personal config edits separately and reapply them as
needed. Each update saves the previous version in `backup-*`. A second
rollback reverses the first. Uninstall renames the entire folder to
`nvim-offline-removed-*`. Check it for personal files before deleting it.

**What does verify check?** New kits record checksums for shipped plugin
code, configuration scripts, parsers, the launcher and the bundled runtime.
Verification checks those files before starting Neovim. It also checks the
lockfile, native completion and sorting libraries, and Mason receipts. It
doesn't run every tool, check your personal settings or authenticate the
kit. Older profiles keep their original dependency checks until you update
from a new kit.

### Recover after an interruption

1. Close all offline editors. The new launcher blocks replacement while
   an editor is open. Older launchers and manually started editors lack this
   protection. Let any installer that is still running finish.
2. If the installer says **Interrupted operation** or **Rollback incomplete**,
   fix any disk space or permission problems. Open the **transfer folder**
   and run `python3 kit.py recover` or `py -3 kit.py recover` on Windows.
   Include the original `--parent` if you used one. A second interruption
   during recovery is safe to retry.
3. For an interrupted first install, recovery sets the incomplete folder
   aside. Run `install` again. For an interrupted update or rollback, recovery
   restores the previous files. Run `verify` before trying again. If it
   reports a damaged program file, run `update` from a trusted, intact kit.

Keep the backup, any `failed-*` folder and the recovery record until your
files are safe. If an original is missing or conflicts with another file,
recovery stops and tells you which paths to inspect. It cannot recreate
lost files or repair filesystem damage. The first release had no recovery
record. For an interrupted operation from that release, preserve the whole
folder and inspect `backup-*` before restoring files manually.

### If something goes wrong

- **Kit contents changed** — copy the whole folder again without editing it.
- **Neovim can expand parts of the path** — choose a directory without
  commas, pipes (`|`), glob patterns (`[x]`, `{a,b}`, `*`, `?`), `#`, `%` or
  dollar expressions like `$user` and `$-`. A trailing `$` in a share name
  is fine. Avoid literal backslashes on Linux and macOS. Use
  `--out-dir` for the build or `--parent` for installation. Quoting helps
  the shell, but Neovim and Lazy still parse runtime paths. The kit checks
  before extraction, update or verification. Recovery, rollback and
  uninstall remain available. Project files can stay where they are.
- **Wrong platform or Python version** — match the platform in the folder
  name and Python in `README.txt`. On Windows you can select a specific
  installed Python with a command like `py -3.12 kit.py install`.
- **Installation failed** — check free space and close running editors.
  An incomplete first install moves into `nvim-offline-failed-*`. A failed
  update automatically attempts to put the previous version back. For a
  hard stop, follow [the recovery steps](#recover-after-an-interruption).
  Only the first release used an empty `.nvim-offline.lock` directory.
  Remove that directory only after confirming no installer is running.
- **Missing tool or parser** — build a kit that includes it online. Run
  `:ConfigHelp offline` to return to this guide.

### How offline mode works

The launcher sets `NVIM_OFFLINE=1` for its Neovim process. The config skips
Lazy bootstrap, automatic plugin installation and update checks, Mason
registry refresh and provisioning, parser installs and Blink downloads.
Installed servers still attach. Explicit download commands, external tools
and custom plugins can still try to use the network.

## Manual seed for an existing profile

An **offline seed** holds plugins, Mason tools and Tree-sitter parsers.
Use this route for custom lists or a standard Neovim layout. Transfer
the matching config separately, including the same `lazy-lock.json`.
The [seed installer](../../scripts/offline-seed.py) uses only Python 3.8+
and its standard library. Substitute `py -3` for `python3` on Windows.

### What the offline machine needs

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

### Build a manual seed online

1. Follow the [first-time setup checklist](../getting-started/setup-reference.md#first-time-setup-checklist).
   Wait for plugins, Mason tools and parsers to finish installing before
   quitting Neovim. Compiling the `gitcommit` parser can take several minutes.
2. Check for missing tools from the config folder, usually
   `~/.config/nvim` or `%LOCALAPPDATA%\nvim` on Windows.

   ```sh
   python3 scripts/offline-seed.py check
   ```

   | Exit code | Next step |
   | --- | --- |
   | 0 | The check reports `complete`. Build the seed. |
   | 1 | Read each `missing` line. Use `:Lazy install`, `:MasonToolsInstall` or `:TSInstall <lang>` to fill the gaps, then check again. |
   | 2 | The check failed. Verify that `nvim` is on PATH, runs without errors and produces a report within five minutes. |

   Run this only from a trusted config. The check loads its `init.lua` and
   local settings with the selected data directory. It ignores shell startup
   overrides, disables ShaDa and uses temporary state, cache and log paths.

   The check reads server aliases from the local Mason registry and uses
   built-in names for the default servers. It does not start the LSP bridge
   to discover package names. Refresh stale metadata with `:MasonUpdate`
   on the build machine before checking a custom server.
   An external executable reported by `:checkhealth config` stays on that
   machine. Each enabled Mason requirement must be present in the seed
   with a valid receipt, recorded files and any requested version.
   `:MasonToolsInstall` handles the non-server list. For a missing server
   use the package name and pin shown in the health report.
3. Build the archive in a transfer directory.

   ```sh
   python3 scripts/offline-seed.py build --out-dir ~/transfer
   ```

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
   can't run. With Git on PATH, it also checks each plugin against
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

   | Option | Effect |
   |--------|--------|
   | `--data-dir DIR` | Read another data folder than this config's `stdpath('data')` |
   | `--only lazy,site` | Pack only some parts (`lazy`, `mason`, `site`) |
   | `--allow-mismatch` | Warn and continue on completeness gaps, revision mismatches or tracked plugin edits. Missing locked plugin directories still fail |
   | `--no-check` | Skip the Neovim-based completeness check |

Copy the config zip, the seed **and its `.sha256` file** to the offline
machine. A seed is executable code (plugins, Mason binaries, parsers), so
treat it like an installer. The `.sha256` file catches a damaged copy, but
someone who can swap the seed can swap that file too. If the seed passes
through hands or storage you don't control, write the hash down on the build
machine and pass it with `--sha256` on the offline one.

### Install a manual seed offline

1. [Verify and extract the config zip](install-update-uninstall.md#install-from-a-zip).
   Stop after the extraction step.
2. In the shell for the intended profile, run
   `nvim --headless -u NONE -i NONE -c "echo stdpath('config')" -c qa`.
   This prints the config directory without starting the plugin manager.
   Change to that exact directory in your shell. Its copy of the installer
   selects the matching data folder, including for a side-by-side profile
   such as `nvim-new`. Substitute your seed's path in the command below.

   ```sh
   python3 ./scripts/offline-seed.py install "$HOME/transfer/nvim-offline-seed_linux-x64_lock-60c75712.tar.gz"
   ```

   On Windows (PowerShell):

   ```powershell
   py -3 .\scripts\offline-seed.py install "D:\transfer\nvim-offline-seed_windows-x64_lock-60c75712.zip"
   ```

   What the installer does, in order, stopping at the first problem:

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
      and reported as incomplete. POSIX launcher repair is best-effort: unsupported
      scripts can remain unchanged, and successful installation does not prove
      every entry point is portable. Smoke-test the commands you need and reinstall
      unsupported packages at the final path. An incomplete
      repair exits with an error after installation; any previous data remains
      in the backup. General virtual environments are not fully portable.

   | Option | Effect |
   |--------|--------|
   | `--data-dir DIR` | Install into another data folder than this config's `stdpath('data')` |
   | `--force` | Replace existing `lazy/`, `mason/`, `site/` (the old ones go to the backup folder) |
   | `--sha256 HEX` | The hash to expect, from a source you trust (default: the `.sha256` file) |
   | `--no-verify` | Skip the checksum comparison (for a seed you built yourself without one) |
   | `--allow-lock-mismatch` | Install when the config lockfile differs, is missing or cannot be read. Plugins run at the seed’s commits. Restore the matching config and lockfile to reproduce the installation. |
   | `--allow-platform-mismatch` | Install a seed built for another OS or CPU (its native tools won't run) |
   | `--max-total-mb N`, `--max-file-mb N`, `--max-entries N` | Size limits (defaults 16384, 4096, 1000000; a real seed is about 1.3 GB unpacked, about 50,000 entries) |
3. Enable offline mode before starting Neovim. In a new `local.lua` in the
   installed config folder, put the following line. If you have settings
   already, add `nvim_offline = true` to the existing `globals` table instead.

   ```lua
   return { globals = { nvim_offline = true } }
   ```

4. Start `nvim` and run `:checkhealth config`. Check the plugin and tool lists
   with `:Lazy` and `:Mason`.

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

Rebuild the seed after anything that changes what gets downloaded:
`lazy-lock.json` (plugin updates), the Mason lists (`lua/plugins/mason.lua`)
or the parser list (`lua/plugins/treesitter.lua`).
Doc or keymap changes don't need a new seed. A new lockfile gives the seed a
new name, so an old seed next to a new config is easy to spot.

When updating from bundled Scoper, use a seed containing `lazy/scoper-lua/`.
An older seed lacks the plugin even if you bypass the lockfile check. The
default database worker uses Neovim, so no Scoper executable is required.
After installation, run `:ScoperStatus` to check that the plugin loaded.
The seed excludes [personal scopes and build selections](state-files.md#scoper).

## What still needs the network

On the offline machine these fail, just as they would anywhere without a
connection: `:Lazy update` / `:Lazy sync` / `:Lazy restore` to another
commit, `:MasonInstall`, `:MasonToolsUpdate`, `:TSInstall` / `:TSUpdate`.
Offline mode disables the daily update check. To update, build a
new seed online and install it with `--force`. The old `lazy/`, `mason/`
and `site/` go to `offline-seed-backup-*/`; delete that folder once the new
seed works.


## Roll back a seed

Quit all editors using the destination data directory. Restore the matching
config and lockfile. If you kept the old seed, install it with `--force`.

For a manual rollback, list the archive you installed with
`python3 -m tarfile -l "seed.tar.gz"` or `python3 -m zipfile -l "seed.zip"`,
using the actual filename. Identify which of `lazy/`, `mason/` and `site/`
have entries, and locate the backup directory printed by that installation. Move the new manifest and each **included** directory to an
unused holding directory outside the data folder. Move the entries from
that installation's backup back to their original names, including its
previous manifest if present. An entry with no previous copy stays absent.
For example, a `--only lazy` update replaces the plugin directory and manifest.
Keep Mason, parsers and unrelated state in place. Start Neovim with the
restored config and verify your tools before discarding the held copies.
