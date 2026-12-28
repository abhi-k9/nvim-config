# Install Neovim without internet access

Build one **kit** on a connected computer, copy the folder to the offline
computer and run the installer there. It keeps everything in `nvim-offline`
under your home folder. You can keep using your regular Neovim alongside it.

**Match the destination.** Build a Windows x64 kit on Windows x64, a Linux
x64 kit on Linux x64 and an Apple silicon kit on macOS arm64. A matching
VM works too. The parsers and tools contain native code. Use compatible
system libraries, especially on Linux. You can switch shells between steps.

Already have a customized installation you want to copy? Use the
[manual seed instructions](offline-seed.md) instead.

Already have a kit? Jump to [install and launch](#2-install-on-the-offline-machine),
[verify, update, roll back or uninstall](#update-check-or-undo) or
[recover after interruption](#recover-after-an-interruption).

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

Check `git status` for a clean working tree. Run `git rev-parse HEAD` and
record the first eight characters to compare with the installed kit.

Use `python` if that is how you start Python 3. In the build command,
change `cpp` to `core` or `full` as needed. The builder uses an empty
profile and the committed config. It leaves your installed plugins,
private settings and projects alone.

- **Include Neovim itself** by adding `--nvim-dir "../nvim-linux-x86_64"`
  to the build command. Substitute your extracted [Neovim release](https://github.com/neovim/neovim/releases)
  folder containing `bin` and `share`, such as `../nvim-win64` on Windows.
- **Skip Blink's native download** by adding `--lua`. Completion still works.
  Telescope also has a Lua fallback when the native sorter cannot be built.

Run **one** build command for your platform.

**Windows** in PowerShell or Command Prompt

```powershell
py -3 scripts/offline-kit.py build --profile cpp --out-dir ../kits
```

**macOS or Linux** in zsh, Bash, fish, sh, dash or PowerShell

```sh
python3 scripts/offline-kit.py build --profile cpp --out-dir ../kits
```

### Check the transfer

- [ ] **Build.** Wait for `Copy the entire folder` and a `SHA256SUMS digest`.
  The first build can take several minutes. Check the folder name for
  the chosen profile, OS, CPU architecture and commit.
- [ ] **Copy.** Transfer that entire folder. At the destination look for
  `kit.py`, `README.txt`, `SHA256SUMS` and the compressed archive under
  `dependencies/`. Keep the archive compressed. Preserve executable
  permissions for a bundled runtime on macOS or Linux.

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
npm. For a custom installation path, read **Want a different location?**
below before running the commands.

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

### Verify the offline editor

- [ ] **Install.** Wait for `Verified` followed by your profile, the first
  eight characters of the commit and a launcher path. If any differ,
  [check the kit](#if-something-goes-wrong) before continuing.
- [ ] **Launch from the installed path.** Run `:echo $NVIM_OFFLINE`.
  Expect `1`. `:echo stdpath('config')` should end in
  `nvim-offline/app/config/nvim` (backslashes on Windows). Plain `nvim`
  still selects your usual profile.
- [ ] **Try a real file.** Run `:checkhealth config`. Look for
  `Offline mode is active`. Open a file you use and try a feature included
  in the profile. For `cpp` check `:checkhealth vim.lsp` for clangd in
  a C++ project. For `full` check the Node version against installed tools
  in the health report. Core omits extra language servers. If a package
  is missing, rebuild the kit on the connected machine.

Keep a trusted copy of the transfer folder for maintenance. You can now
remove the transfer drive. The kit ignores `VIMINIT`, `EXINIT` and `NVIM_RPLUGIN_MANIFEST`
from the calling shell. Both the builder and launcher point `XDG_CONFIG_DIRS`
and `XDG_DATA_DIRS` inside their own profiles so system plugins cannot
supply a missing dependency. The launcher still honors `SCOPER_STATE_DIR`
and `SCOPER_EXECUTABLE`. Unset them to use the kit defaults.
Install Git locally for Git workflows and ripgrep for project searches. Compilers,
SDKs and project dependencies stay separate.

### Update, check or undo

Keep each kit's config, plugin manager and lockfile together. Older kits can
keep using their bundled upstream manager. To migrate, build a new kit
from the updated checkout and use `update` below. Offline startup skips
manager migration. After `verify` succeeds, launch twice and check that
`:Lazy` opens both times. The new kit includes `:ConfigHelp manager`.
Use the bundled verifier even if Git is unavailable.

Close the offline editor first. Run these commands in the transfer folder
containing `kit.py`. Repeat your original `--parent` option if you used one.
On Windows use `py -3` in place of `python3`. The PowerShell shortcuts
use the default location.

| Goal | Command | PowerShell shortcut |
| --- | --- | --- |
| Check installed dependencies | `python3 kit.py verify` | `./Verify.ps1` |
| Install a newer kit or switch profiles | `python3 kit.py update` from the **new** folder | `./Update.ps1` |
| Restore the previous installation | `python3 kit.py rollback` | `./Rollback.ps1` |
| Finish recovery after an interruption | `python3 kit.py recover` | `./Recover.ps1` |
| Move the installation aside | `python3 kit.py uninstall` | `./Uninstall.ps1` |

- **Update.** Pull the new config on the connected computer, repeat
  [step 1](#1-build-the-kit-on-a-connected-computer) and transfer the
  new kit. Use a fresh output folder if the name already exists.
  Back up local settings before running `update`. It replaces the config,
  bundled runtime, launcher and dependencies. Sessions, breakpoints, scopes
  and undo stay in place. Check `Previous version saved under` for the
  backup location. Reapply your settings and run `verify`. Expect the
  new profile and revision, then [test the launcher](#verify-the-offline-editor).
- **Roll back.** Each update saves the previous version in `backup-*`.
  Check that `verify` reports the previous revision and profile. A second
  rollback reverses the first.
- **Uninstall.** The installer renames the whole profile to
  `nvim-offline-removed-*`. Open the folder printed after `Uninstalled`
  and check for personal files before deleting it.
  Leave your regular Neovim folders alone.

**What does verify check?** New kits record checksums for shipped plugin
code, configuration scripts, parsers, the launcher and the bundled runtime.
Verification checks those files before starting Neovim. It also checks the
lockfile, native completion and sorting libraries, and Mason receipts. It
doesn't run every tool, check your personal settings or authenticate the
kit. Older profiles keep their original dependency checks until you update
from a new kit.

### Recover after an interruption

1. [ ] Close all offline editors. The new launcher blocks replacement while
   an editor is open. Older launchers and manually started editors lack this
   protection. Let any installer that is still running finish.
2. [ ] If the installer says **Interrupted operation** or **Rollback incomplete**,
   fix any disk space or permission problems. Open the **transfer folder**
   and run `python3 kit.py recover` or `py -3 kit.py recover` on Windows.
   Include the original `--parent` if you used one. A second interruption
   during recovery is safe to retry. Expect `Incomplete install saved`
   or `Restored the previous installation`. If recovery names a missing or
   conflicting file, stop and preserve both copies.
3. [ ] For an interrupted first install, recovery sets the incomplete folder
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

If you need your own package lists or a standard Neovim folder layout,
[build and install a manual seed](offline-seed.md). This route keeps the
config separate from the dependencies. The `kit.py` commands above apply
only to the standalone kit.
