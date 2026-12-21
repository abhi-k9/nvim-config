# Share a plugin update

For maintainers changing the tested plugin versions in `lazy-lock.json`.
To use a published version, follow the [normal update instructions](../workflows/install-update-uninstall.md#update-an-installed-git-checkout).
To undo an update, [recover the desired lockfile first](../workflows/install-update-uninstall.md#roll-back).

## Review and test the change

1. Save local work and close Neovim. Check `git status`. Preserve any
   existing changes to the lockfile before pulling. If necessary,
   [resolve conflicts](../workflows/update-recovery.md) first.
2. From a clean `main` tracking the project, run `git pull --ff-only`,
   then `git switch -c update-plugin-lock` with an unused branch name.
   Check [dependency drift](testing.md#dependency-audit) and the
   [compatibility checks](#forks-and-compatibility-checks) below.
3. In Neovim, prefer a targeted update such as `:Lazy update snacks.nvim`.
   Use `:Lazy update` for a planned refresh of all eligible dependencies.
   Wait for builds. Run `:checkhealth config`, relevant plugin health
   checks and the affected editing, search, LSP or debugging workflows.
4. Quit all editors so none can rewrite the lockfile during review.
   Review `git diff HEAD -- lazy-lock.json` alongside any spec edits.
   Run [`make ci`](testing.md#testing) and relevant integration tests.
   If local tooling is missing, describe exactly what you verified
   and require hosted CI before merging.

## Publish the reviewed pins

For a lockfile-only update, review and stage just that file. If the
spec also changes, include it in the same commit and review both.
An automatic rewrite alone is insufficient reason to publish a change.

```sh
git status
git add -- lazy-lock.json
git diff --cached
```

If the staged diff contains only the intended change and verification
is complete, commit and push the branch to a remote you can write to.

```sh
git commit -m "Update tested Neovim plugin versions"
git push -u origin HEAD
```

Use `git push -u fork HEAD` if your writable remote is named `fork`.
Open a PR against `main` and check the hosted results. On a rejected
push, integrate newer changes and verify the resulting pins again.
Never force-push a shared branch.

Mason tools and parsers have [separate update commands](../workflows/install-update-uninstall.md#update-tools-and-parsers).
[Action pins](testing.md#update-github-actions) are independent too.
A new lockfile requires a [matching offline seed](../workflows/offline-seed.md#keeping-a-seed-current).

## Forks and compatibility checks

Lazy follows each spec’s branch, version range or explicit commit. Blink selects
release tags. The plugins below have explicit commits
that stay in place during `:Lazy update`. For an intentional change, update
the corresponding spec and `lazy-lock.json` together.

| Plugin | Spec |
|---|---|
| auto-session | `lua/plugins/session.lua` |
| Bufferline | `lua/plugins/ui.lua` |
| Diffview+ (`dlyongemallo/diffview-plus.nvim`) | `lua/plugins/git.lua` |
| Plenary | `lua/plugins/finder.lua` |
| Scoper | `lua/plugins/scoper.lua` |

The standalone Scoper suite manages its own Plenary revision.

| Dependency | Contract to verify before switching source or removing a workaround |
|---|---|
| auto-session fork | [Check the fork writer and host hooks](testing.md#checking-an-auto-session-upgrade), retry a failed deletion in Telescope and restore an active review after restart. |
| Scope fork | Check `:ScopeList!` with a shared file and a modified draft. Verify the [session integration](../configuration/search-session-configuration.md#sessions-and-global-buffers) restores hidden files and leaves global-buffer mode alone. |
| Bufferline fork | Check numeric labels against jump targets after pinning, `is_pinned(bufnr)`, diagnostic caching, and compact rendering. Restore a session with hidden buffers, a custom order and a pinned filename containing a comma. [Migration and rollback](../configuration/editing-ui-configuration.md#migrating-saved-pins) |
| TODO comments fork | Check timestamps, comment jumps and [location-list ownership](testing.md#checking-todo-marker-matches). |
| Plenary fork | Run [the Telescope path spec](../../tests/plenary_filesystem_spec.lua) with the [host runner](testing.md#install-the-test-runner), then run `make ci`. It checks real file entries and preview contents, including POSIX symlinks and literal punctuation. |
| scoper-lua | Run `make test` and `make test-scoper`. Check scoped search, build selection and clangd reloads. |
| nvim-ufo fork | Open a folded buffer and peek a fold with `K`. |
| which-key fork | Press Space and check the leader groups. Pause after `v` and verify the statusline changes before you move. Check [mode triggers and contextual help](testing.md#changing-a-fork-integration). |
| DAP UI fork | Verify repeated open/close, immediate reopen after a control-buffer wipe and floating-window cleanup. Test the separate fixed-width guard independently. [Lifecycle checks](../configuration/debug-terminal-configuration.md#dap-ui-fork-and-toolbar-lifecycle) |
| DAP virtual text fork | Check current-frame inline values and the optional all-frames mode. Deliver a delayed variables response after switching sessions and verify the focused session’s values stay visible. |
| Persistent breakpoints fork | Before switching, verify that the candidate reads existing project stores, preserves all breakpoint fields, rejects stale writes, exports pending edits with `:PBExport`, and reports failed clears. Back up the stores before a trial. [Storage and recovery](../workflows/breakpoint-persistence.md) |
| Toggleterm fork | Start `:3TermFocus` from a one-line buffer before loading Toggleterm. Check `<leader>tp` in a linked worktree, `<leader>tm` with one shell, and [terminal lifecycle tests](testing.md#checking-terminal-integration). |
| Diffview+ | Check working-copy pinning, worktree overview, selected-line history and merge help. Reopen a saved review in a fresh editor and verify the index pane contains the staged text. |
| Trouble fork | Run the Trouble lifecycle spec. Check that a single reference stays visible, closing the source window allows reopening the panel, and a late result leaves the reopened list intact. |
| Neo-tree | The optional Scoper filter wraps the renderer’s `show_nodes`. Replace the wrapper when a supported filter hook can preserve mixed directories, nested files and toggle restoration. Run the Scoper explorer spec against the candidate. |
