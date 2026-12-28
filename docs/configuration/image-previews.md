# Optional local-image previews

## Quick start

Start with `:ImageOpen path/to/image.png`. **The system viewer opens by
default.** To preview inside Neovim, [install ImageMagick](#platforms-and-dependencies),
use a terminal that supports Kitty graphics and enable previews below.

| Command | What opens |
| --- | --- |
| `:ImageOpen` | The image named by the current buffer. In Markdown, supply the image path explicitly. |
| `:ImageOpen path/to/image.png` | The local file at that path. Press Tab for filename completion, including escaping spaces, `%` and `#`. |
| `:ImageOpen! path/to/image.png` | The file in the system viewer, even with terminal previews enabled. Omit the path to use the current file. |

Relative paths start from the invoking window's working directory. Check
`:pwd` after `:lcd` or `:tcd`. Scoper's root and filters have no effect here.
Use `~/` for your home directory and Vim filename escaping for special
characters. On Unix, a backslash in a filename is literal.

Merge the `images` table into [local.lua](customization.md) next to
`init.lua` and restart Neovim.

```lua
return {
  images = {
    enabled = true,
    fallback = "external", -- Use "notify" to report errors without opening an app.
    timeout_ms = 15000,    -- Allow 15 seconds to prepare the preview.
  },
}
```

- [ ] Run `:checkhealth config`. Check **Optional image previews** for
  missing prerequisites. If disabled, verify the active settings file.
- [ ] Repeat `:ImageOpen path/to/image.png` with the same local PNG.
  On a supported terminal expect a read-only preview inside Neovim.
  If the system viewer opens instead, [check the fallback](#troubleshooting-and-verification).
- [ ] Press `q` or Esc. The preview should close and return you to editing.
  To test the system viewer, reopen the preview and press `e`. It should
  close and request the original image in the external app.

Use `:ConfigHelp images` to read this guide in Neovim.

[The plugin spec](../../lua/plugins/images.lua) loads **snacks.nvim** on
demand for previews or [Git permalinks](../workflows/git-review.md#link-to-committed-lines). [Scrolling](editing-ui-configuration.md#scrolling)
works independently. Disabling Snacks with `{ "folke/snacks.nvim",
enabled = false }` under `plugins` leaves the command and fallback available.
Use `:Lazy restore snacks.nvim` for the current lockfile revision. To undo
an update, first recover the previous lockfile. See the
[plugin-update and rollback workflow](../development/plugin-updates.md).

## Platforms and dependencies

The terminal emulator needs the **Kitty Graphics Protocol**. Switching
shells between Bash, PowerShell and cmd leaves that capability unchanged.
A terminal with only Sixel graphics will use the fallback.

| Environment | Terminal preview | System-viewer fallback |
| --- | --- | --- |
| CachyOS / Ubuntu | Kitty or Ghostty; upstream also lists limited WezTerm support. | `xdg-open` and an image association in the desktop session. |
| macOS | Kitty or Ghostty; limited WezTerm support. Other terminals need compatible graphics support. | macOS `open` and the image's file association. |
| Native Windows | Upstream lists limited WezTerm support; verify the particular build/configuration. A Windows Terminal session without Kitty graphics falls back. | `rundll32.exe` with the system file association; no `cmd /c start` or filename interpolation. |
| WSL | Depends on the terminal serving Neovim. Install Linux ImageMagick inside WSL for conversion. | First available `xdg-open` or `wslview`; an opener still needs a working desktop/host association. |
| SSH / remote hosts | Kitty graphics must reach the terminal; Snacks sends image data when it detects SSH. | Runs on the Neovim host, which may have no desktop. Use `fallback = "notify"` in that case. |

WezTerm support is partial; detection is not a guarantee of correct rendering
in every build. Use `:ImageOpen!` if the result is incomplete. tmux needs graphics
passthrough; Snacks tries to enable passthrough for the pane during detection.
Zellij is unsupported by this renderer.

ImageMagick is required by this profile **even for PNG**, because the pinned
implementation uses its identification step for metadata. Linux/macOS can use
`magick` (ImageMagick 7), or `convert` + `identify` (ImageMagick 6). Windows
requires **`magick`**: Windows' own `convert.exe` is a disk utility.

Install separately, then restart the terminal/editor so PATH changes are visible:

| OS | ImageMagick installation |
| --- | --- |
| CachyOS / Arch | `sudo pacman -S imagemagick` |
| Ubuntu | `sudo apt install imagemagick` |
| macOS / Homebrew | `brew install imagemagick` |
| Windows / winget | `winget install --id ImageMagick.ImageMagick --exact` |

The config does not install these packages automatically. No LuaRocks, Lua
Magick binding, Rust, Node, LaTeX or diagram tool is needed for this profile.

## Scope, fallback and files

The command accepts existing, readable local PNG, JPEG, GIF, WebP, BMP, TIFF,
AVIF, HEIC and ICO files. Codec availability depends on the ImageMagick build;
animated/multi-frame formats use the renderer's first-frame preview. URLs, data
URIs, SVG, PDF, videos and executable paths are outside this command's scope.

This profile provides **explicit floating previews**. It does not install image
file read/write handlers, attach inline Markdown images, fetch remote document
images or render maths/diagrams. Opening or scrolling a document does not start
image tools. To inspect an image referenced by Markdown, run `:ImageOpen` with
a local path relative to `:pwd` in the invoking window. This can differ
from the document’s directory. On Windows use a full path such as
`C:/images/plot.png` to specify the drive explicitly.

Previewing uses an asynchronous private temporary copy. It preserves the original
file and source buffer, handles literal special characters, and avoids stale
path-based renderer caches after an image changes. Closing the preview or
abandoning a request removes its snapshot. Neovim also cleans its private
temporary directory at exit. Decoded output/metadata uses Snacks' normal
`stdpath("cache")/snacks/image` cache; remove that directory with Neovim closed
when you want to reclaim space.

Detection and conversion run asynchronously. A new request cancels the previous
conversion. If you change windows, buffers, directories or modes, or
rename the source with `:file` or `:saveas`, the editor discards a late
result without opening an app or stealing focus. It also drops the preview
and external fallback if the image changes or disappears during preparation.
Otherwise the fallback could open different content at the same path.
Wait for the image to finish saving and retry from the intended window.

Terminal detection, snapshot copying and conversion share the
`timeout_ms` deadline. Choose a positive whole number up to 3,600,000
milliseconds.
A copy already running in the OS may finish after cancellation; its completion
only removes that request's snapshot.
Unavailable plugins/APIs, missing tools, unsupported terminals and decoding
failures use the selected fallback. System-open failures give a useful message;
a successful opener process does not prove an associated GUI displayed the image.

## Troubleshooting and verification

Use `:checkhealth config`'s **Optional image previews** section. Disabled rendering
is informational; opted-in missing ImageMagick is reported. Upstream
`:checkhealth snacks` provides terminal diagnostics, but can list requirements for
other document features outside this profile. Headless editors and GUI frontends
without a compatible terminal use the selected fallback.

Tests cover the default unloaded state, absent prerequisites, malformed APIs,
headless commands, Windows/macOS/Unix opener argv, special filenames, snapshot
cleanup, cache freshness, cancellation, stalled detection/copy/conversion,
immediate I/O submission failures, corrupt images and scoped
closing. An ImageMagick + pinned Snacks fixture decodes images and captures
emitted graphics protocol with terminal detection simulated. Native Windows CI
also runs the standalone command/path fixture. These are not physical-terminal
visual tests on all three OSes; terminal builds, associations and graphical
sessions need local verification.

See the pinned [Snacks image documentation](https://github.com/folke/snacks.nvim/blob/f0b53692ffae53647b2cfd2627e8d9254994fa04/docs/image.md),
[conversion implementation](https://github.com/folke/snacks.nvim/blob/f0b53692ffae53647b2cfd2627e8d9254994fa04/lua/snacks/image/convert.lua)
and [terminal detection](https://github.com/folke/snacks.nvim/blob/f0b53692ffae53647b2cfd2627e8d9254994fa04/lua/snacks/image/terminal.lua).
