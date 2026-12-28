# Glob cheatsheet

Globs select **paths**. For example, `src/**/*.cpp` limits a search to C++
source files under `src`. To search inside those files, enter the text or
regular expression in Grug-Far's **Search** field. Use forward slashes
in glob patterns, including on Windows.

## Common patterns

| Pattern | Matches |
| --- | --- |
| `src/*.cpp` | `.cpp` files directly inside `src` |
| `src/**/*.cpp` | `.cpp` files in `src` and any subdirectory |
| `**/*.cpp` | `.cpp` files at any depth, including the project root |
| `**/*.{cpp,hpp}` | C++ source or header files at any depth |
| `**/test_*.cpp` | Files such as `test_parser.cpp` |
| `**/part?.cpp` | One character after `part`, such as `part1.cpp` |
| `**/part[0-9].cpp` | One digit after `part` |
| `**/{build,vendor}/**` | Contents of directories named `build` or `vendor` |

`*` matches within a single filename or directory name. `**/` crosses
zero or more directories. Use `?` for one character, `[abc]` for one of
the listed characters and `{a,b}` for alternatives. A dot is literal.

## Scoper

```vim
:ScoperAdd **/*.{cpp,hpp}
:ScoperExclude **/{build,vendor}/**
:ScoperShow
:ScoperStatus
```

Use `:ScoperToggle` if status is OFF, then `:ScoperFind` or `:ScoperGrep`.
To check why a particular file appears or disappears, run `:ScoperExplain`
in its buffer. `:ScoperAdd` appends to existing includes. `:ScoperClear`
clears includes and keeps exclusions. Ordinary directories such as `src/`
include their descendants.

- Empty includes mean everything, with exclusions still applied.
- Exclusions always win. Disabling Scoper ignores both lists.
- Use `:ScoperExclude pattern` to exclude a path. A leading `!` in
  `:ScoperAdd` has no special meaning.
- `:ScoperAdd` accepts multiple space-separated entries. Escape spaces inside
  an include, as in `:ScoperAdd my\ dir/**/*.cpp`. `:ScoperExclude` takes its
  entire argument as one pattern, as in `:ScoperExclude **/my dir/**`.
- Prefer `**/*.cpp` for includes at every depth. A slashless **exclude**, such
  as `*.o` or `build`, matches path components at any depth.
- Path suggestions stop once you type glob syntax, avoiding recursive
  completion scans. Enter still adds the pattern.

## Grug-Far (ripgrep engine)

Use **Paths** for starting files/directories, **Files Filter** for globs (one
per line), and **Search** for the text regex. For example:

```text
Search:       old_name
Replacement:  new_name
Paths:        src
Files Filter:
**/*.{cpp,hpp}
!**/generated/**
```

In Files Filter, leading `!` excludes matches. Put exclusions after inclusions:
ripgrep uses the last matching glob, unlike Scoper's unconditional exclusion
precedence. Do not surround Files Filter patterns with shell quotes; spaces
within a line are part of the pattern. Flags can also contain `--glob` options.

Use `:ScoperGrep` to inspect a restricted scope. With active includes or
exclusions, `:ScoperReplace` stops with a warning because Grug-Far can
resolve paths again in a different window when writing. Ordinary `:GrugFar`
ignores the scope. Set **Paths** and **Files Filter** explicitly and inspect
every result before replacing. See
[search configuration](../configuration/search-session-configuration.md)
for scope and replacement boundaries.
