# C++ project-root templates

Put the files you need in the **C++ project root**. Each tool searches
the edited file's directory and its parents. If the project already has
a style or diagnostics policy, review the existing files before merging
any settings from these examples.

To keep your own files outside the checkout, [choose external rules](../../configuration/tooling-configuration.md#external-clang-files-per-project)
with `:ClangFormatFile` for Conform and `:ClangTidyFile` for `:ClangTidy`.
Clangd still discovers its own project configuration.

## Two flavours per tool

Start with the dotfile for the tool you want to configure. Open the
annotated example beside it to see why each setting was chosen.

| Goal | File to put in the project | Annotated example |
| --- | --- | --- |
| Tell clangd which C++ standard to use | [`.clangd`](.clangd) | [clangd.example](clangd.example) |
| Set indentation, braces and include order | [`.clang-format`](.clang-format) | [clang-format.example](clang-format.example) |
| Select static analysis checks and naming rules | [`.clang-tidy`](.clang-tidy) | [clang-tidy.example](clang-tidy.example) |

The formatting and tidy examples use the same settings as their dotfiles.
The clangd example adds warning flags, indexing, diagnostics and inlay
hints. Review these additions before using it as your `.clangd`.

- [ ] **Check the filename.** Use `ls -a` on Linux or macOS,
  `Get-ChildItem -Force` in PowerShell or `dir /a` in Command Prompt.
  Keep the leading dot and remove any `.example` or `.txt` suffix.
- [ ] **For formatting**, check `:ConformInfo` for clang-format. Try
  `<leader>cf` in a small practice file. Compare indentation and braces
  with the chosen style before saving.
- [ ] **For clangd**, reopen a C++ file and check `:checkhealth vim.lsp`
  for an attached client. Check that a known project include resolves.
  For missing headers or unexpected language features, [verify the build](../../scoper/scoper-integration-notes.md#inspect-and-verify)
  before changing flags.

To check a copied file without editing source, run the matching command
from the directory containing the dotfile.

```sh
clang-format --style=file:.clang-format --assume-filename=probe.cpp --dump-config
clang-tidy --config-file=.clang-tidy --verify-config
```

The first prints the effective C++ style. The second reports invalid checks
or options. If a key is unknown, check the tool's `--version` against the
template comments before changing the project policy. These commands test
the standalone tools. Clangd uses its own embedded libraries.

For [clangd logging and position encoding](../../configuration/tooling-configuration.md#clangd-logging-and-position-encoding),
use personal editor settings. The server reads logging flags at startup.
Changing `.clangd` diagnostic rules would change the warnings you see while editing.

## clang-tidy note

Use `.clang-tidy` when the editor and the standalone `clang-tidy` command
should share a policy. For an editor-only policy, the
`Diagnostics.ClangTidy` section of `clangd.example` requests the same
checks. When both are present, clangd applies the section's `Add` and
`Remove` rules on top of the file. Its supported checks and fast-check
filter determine which diagnostics you actually see.

## Reminders

- **Set the C++ standard** to match your build. `.clangd`'s `-std=c++20`
  is appended to each matching file’s flags, after the `compile_commands.json`
  ones, so it overrides the database's `-std` too (and covers headers that
  have no entry). Its `If: PathMatch` excludes `.c` files but includes `.h`.
  Remove `.h` for C headers. The flag does not change the compile language.
  If targets use different standards, remove the project-wide pin or adapt
  the commented headers-only rule to your layout and chosen header standard.
  Project config paths are relative to the directory containing `.clangd`.
  [Compare the saved and effective flags](../../configuration/tooling-configuration.md#inspect-build-flags)
  if the inspector still shows the original standard.
- **If settings appear stale**, check the selected build first. `:ScoperLspReload`
  reconfigures/restarts the current managed project in selected/filtered mode.
  Otherwise use `:lsp restart clangd` (restarts every clangd client).
- See the cheatsheets for [tool concepts](../../cheatsheets/clang-tools.html)
  and [template values](../../cheatsheets/clang-settings-reference.html).
- Consult the upstream guides on [clangd configuration and precedence](https://clangd.llvm.org/config),
  [header compile-command inference](https://clangd.llvm.org/design/compile-commands),
  [clang-format options and semantic caveats](https://clang.llvm.org/docs/ClangFormatStyleOptions.html),
  and [clang-tidy suppression syntax](https://clang.llvm.org/extra/clang-tidy/#suppressing-undesired-diagnostics).
