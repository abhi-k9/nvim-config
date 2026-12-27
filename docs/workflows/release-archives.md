# Install or update from a release ZIP

Choose a ZIP for a packaged snapshot. A [Git checkout](install-update-uninstall.md#clone-directly-into-neovims-config-folder)
is easier to update regularly. The ZIP contains the config and plugin
lockfile. Plugins still need Git and internet access on first launch,
unless you [bring a matching seed](offline-seed.md).

[Install](#install-from-a-zip) · [Update](#update-to-a-new-zip) · [Roll back](#roll-back-a-zip)

## Verify the download

Download [nvim-config.zip](https://github.com/abhi-k9/nvim-config/releases/latest/download/nvim-config.zip)
and [nvim-config.zip.sha256](https://github.com/abhi-k9/nvim-config/releases/latest/download/nvim-config.zip.sha256)
from the **same [release](https://github.com/abhi-k9/nvim-config/releases)**.
Open a terminal in the folder containing both files. Run the check for
your platform before extracting anything.

**Linux · Bash, Zsh or Fish**

```sh
sha256sum -c nvim-config.zip.sha256
```

**macOS · Bash, Zsh or Fish**

```sh
shasum -a 256 -c nvim-config.zip.sha256
```

Expect `nvim-config.zip: OK` on either platform.

**PowerShell · Windows, macOS or Linux**

Run this block together.

```powershell
& {
    $ErrorActionPreference = 'Stop'
    $expected = ((Get-Content -Raw -LiteralPath ./nvim-config.zip.sha256).Trim() -split '\s+')[0]
    $actual = (Get-FileHash -LiteralPath ./nvim-config.zip -Algorithm SHA256).Hash
    if ($expected -notmatch '^[0-9a-fA-F]{64}$' -or $actual -ne $expected) {
        throw 'Checksum mismatch'
    }
    'nvim-config.zip: OK'
}
```

Expect `nvim-config.zip: OK`.

**Windows · Command Prompt**

```cmd
certutil -hashfile nvim-config.zip SHA256
type nvim-config.zip.sha256
```

Compare all 64 hexadecimal digits, ignoring case and spaces.

**If a check fails or the values differ, stop and download both files again.**

## Stage the files

Use an **unused** folder called `nvim-stage` beside the downloads. Extract
there with your file manager or one of these commands. Run each step
separately and stop on any error.

| Shell | Extract |
| --- | --- |
| Bash, Zsh or Fish on Linux or macOS | `unzip -q nvim-config.zip -d nvim-stage` |
| PowerShell | `Expand-Archive -LiteralPath ./nvim-config.zip -DestinationPath ./nvim-stage -ErrorAction Stop` |
| Command Prompt on Windows 10+ with tar | `mkdir nvim-stage` then `tar -xf nvim-config.zip -C nvim-stage` |

On Linux, install `unzip` with apt, dnf or pacman if needed. With
`bsdtar` you can also create the empty folder first and run
`bsdtar -xf nvim-config.zip -C nvim-stage`. Python's `python3 -m zipfile -e nvim-config.zip nvim-stage`
also works. It drops executable bits, so use `chmod +x .githooks/pre-commit scripts/offline-seed.py`
in the installed config folder on Unix if you use those scripts directly.

Check for `nvim-stage/nvim/init.lua`, `nvim-stage/nvim/lua/` and
`nvim-stage/nvim/lazy-lock.json`. **Code → Download ZIP** and GitHub's
automatic source archives have a different checksum and may use
`nvim-config-main/` or a tag name. Move the folder containing `init.lua`,
including hidden files. Never extract over the live config.

## Install from a ZIP

1. [ ] **Prepare the release.** Check [online prerequisites](../getting-started/setup-reference.md#required)
   or [offline requirements](offline-seed.md#what-the-offline-machine-needs).
   [Verify the download](#verify-the-download) and [stage the files](#stage-the-files).
   Continue only if the checksum matches and the staged `nvim` folder
   contains `init.lua`, `lua/` and `lazy-lock.json`.
2. [ ] **Check the destination.** In your intended [profile](install-update-uninstall.md#try-it-next-to-your-current-config),
   run `nvim --headless -u NONE -i NONE -c "echo stdpath('config')" -c qa`.
   You should see the intended profile path. If it already exists, follow the [update steps](#update-to-a-new-zip)
   or [back up a different setup](install-update-uninstall.md#if-the-config-folder-already-contains-files).
3. [ ] **Move the folder.** Create the parent folder if needed. Move the staged `nvim` folder to
   the exact printed path. For example, for a trial profile the file should
   end up at `nvim-new/init.lua`. Check for accidental `nvim/nvim/init.lua` nesting.
4. [ ] **Check startup.** Online, follow the [first launch checklist](../getting-started/setup-reference.md#first-launch).
   `:echo $MYVIMRC` should point to the installed `init.lua`. Offline, return
   to the [seed installer](offline-seed.md#install-a-manual-seed-offline)
   **before** starting Neovim.

## Update to a new ZIP

1. [ ] Read the [upgrade notes](../../CHANGES.md). [Verify](#verify-the-download)
   and [stage](#stage-the-files) the new release. Confirm the checksum and
   folder layout while the old release is still in place.
2. [ ] [Back up your work and close all editors](maintenance.md#before-moving-files).
   Rename the active config to an unused sibling name such as `nvim.before-update`.
   Check that the backup contains the old `init.lua` and `lazy-lock.json`.
   Leave data, state and cache in place. This keeps sessions, scopes,
   breakpoints and undo history available.
3. [ ] Move the staged folder into the original config location. Check for
   `init.lua` directly inside it. If the move fails, [restore the old folder](#roll-back-a-zip)
   before starting Neovim.
4. [ ] Copy back your personal `local.lua` or `local.json` if used. `local.lua`
   takes precedence. Review other changes individually. Keep the new
   defaults and lockfile together. From the parent folder you can compare
   the two default installations with `git diff --no-index nvim.before-update nvim`.
   Exit status 1 means the folders differ.
5. [ ] Online, [restore the tested plugins](install-update-uninstall.md#restore-the-tested-plugins).
   Offline, [update the matching seed](offline-seed.md#keeping-a-seed-current)
   before launching. Run `:ConfigValidate` and `:checkhealth config`.
   If you use personal settings, check that they loaded. Review warnings and
   reopen a familiar project. Keep the backup until those checks pass.

## Roll back a ZIP

- [ ] Close Neovim and confirm the backup contains the old `init.lua`
  and `lazy-lock.json`. Move the failed installation to an unused name
  if it is still in place.
- [ ] Rename the backup to the original config name. Check that both
  files are directly inside the restored folder.
- [ ] If the previous release used another plugin source, restore the matching
  [Lazy](install-update-uninstall.md#if-migration-stops) or [Neo-tree](update-recovery.md#neo-tree)
  checkout before opening the editor.
- [ ] Online, [restore the tested plugins](install-update-uninstall.md#restore-the-tested-plugins).
  Offline, [restore the matching seed](offline-seed.md#roll-back-a-seed)
  before starting Neovim. Check `:echo $MYVIMRC` for the original path
  and retry the feature that failed. Keep both copies until it works.
