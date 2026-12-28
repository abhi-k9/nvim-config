-- Neovim calls check() in this module for :checkhealth config. Report
-- which tools this profile can use, why an installer skipped a tool and
-- whether the editor can write its state files. Keep the section names
-- in sync with docs/configuration/config-reference.md.

local M = {}

local h = vim.health

local tools = require("config.tooling")
local inventory = require("config.health_tools")

local function check(item, label, level, why, choices)
  if item then
    local suffix = choices and (" (" .. item.argv[1] .. ")") or ""
    if item.failure then
      h.warn(label .. " — found (version unknown), probe " .. item.failure .. suffix)
    else
      h.ok(label .. " — " .. (item.version or "found (version unknown)") .. suffix)
    end
    return
  end
  local reason = choices and " not found (looked for: " .. table.concat(choices, ", ") .. ")"
    or " not found on PATH"
  h[level](label .. reason, why)
end

-- A WindowsApps path can be a working interpreter or a Store shortcut.
-- Probe with arguments so the shortcut cannot launch the Store.
local function check_python(candidates, why, explicit)
  local stub
  for _, item in ipairs(candidates) do
    local bin = item.argv[1]
    if item.version and item.version:match("^Python 3%.") then
      h.ok(("Python 3 — %s (%s)"):format(item.version, bin))
      return
    end
    local path = vim.fn.exepath(bin)
    if tools.is_windows_store_alias(path) then stub = path end
  end
  if stub then
    h.warn(
      "Python 3: Microsoft Store execution alias is not a working interpreter (" .. stub .. ")",
      why
    )
  elseif explicit then
    h.warn("Configured Python 3 probe failed (" .. explicit .. ")", why)
  else
    h.warn("Python 3 not found (looked for: python3, python)", why)
  end
end

local compilers, finders = { "cc", "clang", "gcc", "cl" }, { "fd", "fdfind" }
local function gather(profile, parser_builds)
  local settings = require("config.settings")
  local probes = require("config.health_probes").new()
  local request = probes.request
  local function first(bins)
    for _, bin in ipairs(bins) do
      if probes.have(bin) then return request(bin) end
    end
  end
  local selected = profile.selected
  local p = { git = request("git"), have = probes.have }
  if parser_builds then
    p.explicit_cc = settings.get("tools.executables.compiler", vim.env.CC)
    if p.explicit_cc then
      if type(p.explicit_cc) == "string" then p.compiler = request(p.explicit_cc) end
    else
      p.msvc = tools.msvc_install_path()
      if not p.msvc then p.compiler = first(compilers) end
    end
    p.ts, p.curl, p.tar = request("tree-sitter"), request("curl"), request("tar")
  end
  if profile.downloads and not p.curl then p.downloader = first(tools.mason_downloaders()) end
  p.rg, p.fd = request("rg"), first(finders)
  p.cpp = selected.clangd or selected["clang-format"] or selected.cpptools or selected.codelldb
  if p.cpp and not selected["clang-tidy"] then p.tidy = request("clang-tidy") end
  if profile.node then p.node = request("node") end
  if selected["rust-analyzer"] then p.cargo = request("cargo") end
  p.development =
    settings.get("tools.development", selected["lua-language-server"] or selected.stylua)
  if p.development then
    if not selected.luacheck then p.luacheck = request("luacheck") end
    if not selected.stylua then p.stylua = request("stylua") end
  end
  if profile.python then
    p.explicit = settings.get("tools.executables.python")
    if type(p.explicit) == "string" then p.custom = request(p.explicit) end
  end
  -- Try alternatives only on failure. Mason resolves PATH independently
  -- of the optional custom runtime, and only pending PyPI installs need it.
  p.python = {}
  local candidates, imports = tools.python_candidates()
  if profile.needs_python then
    p.python[1] = request("python3")
    imports = request(candidates[1], tools.python_check)
  end
  probes.run()
  if profile.needs_python then
    if not (p.python[1] and (p.python[1].version or ""):match("^Python 3%.")) then
      p.python[#p.python + 1] = request("python")
    end
    if not (imports and imports.ok) then imports = request(candidates[2], tools.python_check) end
    probes.run()
  end
  p.python_ready = function()
    return imports and imports.ok
  end
  return p
end

-- Neovim creates some state directories on first use. For a missing
-- directory, check whether the nearest existing parent allows writes.
-- The caller passes one path, which may end in a double separator.
local function check_state_dir(label, path, why)
  if not path or path == "" then
    h.warn(label .. " is not set", why)
    return
  end
  -- Check the stored spelling first. On POSIX a symlink followed by ".."
  -- can lead somewhere else entirely. Walk up a missing tail, but never
  -- assume that missing/.. reaches the directory above missing.
  local dir = path
  while true do
    local stat, _, code = vim.uv.fs_stat(dir)
    if stat and stat.type == "directory" then
      local resolved = require("config.util").literal_path(dir, true) or dir
      if vim.fn.filewritable(dir) ~= 2 then
        h.error(("%s is not writable (%s)"):format(label, resolved), why)
      elseif dir == path then
        h.ok(("%s — writable (%s)"):format(label, resolved))
      else
        h.ok(
          ("%s — not created yet; will be made under a writable parent (%s)"):format(
            label,
            resolved
          )
        )
      end
      return
    end
    -- lstat also sees dangling links. Neither a broken link nor a file
    -- blocking the path can be repaired by creating missing directories.
    if code ~= "ENOENT" or vim.fs.basename(dir) == ".." or vim.uv.fs_lstat(dir) then break end
    local parent = vim.fs.dirname(dir)
    if parent == dir then break end
    dir = parent
  end
  h.error(("%s cannot be created — check directory path (%s)"):format(label, path), why)
end

function M.check()
  -- Resolve Mason first so PATH includes its configured launchers and
  -- Windows tar shim. Never initialize the bridge or refresh a registry here.
  local mason_ok = pcall(require, "mason")
  local intent = require("config.tool_intent")
  local declared_ok, declared, unavailable = pcall(intent.resolved)
  local parser_builds = declared_ok and intent.parser_provisioning(declared.parsers)
  local intent_ok, profile = declared_ok, declared
  if declared_ok then
    intent_ok, profile = pcall(inventory.collect, declared)
  end
  local intent_error
  if not intent_ok then
    intent_error = tostring(profile)
    profile = { selected = {} }
  end
  local selected = profile.selected
  local p = gather(profile, parser_builds)

  -- ── Neovim itself ─────────────────────────────────────────────────────────
  h.start("Neovim")
  if vim.g.nvim_offline then
    h.info(
      "Offline mode is active. Automatic downloads are disabled. Run :ConfigHelp offline for updates."
    )
  end
  local v = vim.version()
  local vstr = ("%d.%d.%d"):format(v.major, v.minor, v.patch)
  -- The floor comes from init.lua (vim.g.config_min_nvim); the literal is
  -- only a fallback for a health run outside the normal init
  -- (e.g. `nvim -u NONE +checkhealth`).
  local min = vim.g.config_min_nvim or "0.13.0"
  if vim.fn.has("nvim-" .. min) == 1 then
    h.ok(("Neovim %s (meets the %s minimum)"):format(vstr, min))
  else
    h.error(("Neovim %s is below the required %s"):format(vstr, min), {
      "Upgrade Neovim — init.lua refuses to load older versions.",
    })
  end
  -- 'exrc' runs .nvim.lua / .nvimrc / .exrc from the cwd and its parent
  -- directories — only after you approve each file with :trust
  -- (vim.secure). Surface the setting so it stays a conscious choice.
  if vim.o.exrc then
    h.info(
      "'exrc' is ON: .nvim.lua/.exrc files in the cwd and its parent directories "
        .. "run once you :trust them (revoke with :trust ++remove). A trusted file "
        .. "in a parent applies to every project below it. Disable in "
        .. "local.lua with options.exrc=false."
    )
  end

  -- ── Core system prerequisites Mason cannot provide ────────────────────────
  h.start("Core prerequisites (must be on PATH — Mason cannot supply these)")
  local offline_help = "For installation from an offline seed, run :ConfigHelp offline"
  check(p.git, "git", "error", {
    "Required by lazy.nvim to clone/update plugins and by Mason.",
    offline_help,
  })
  if parser_builds then
    if p.explicit_cc and type(p.explicit_cc) ~= "string" then
      h.warn("Invalid tools.executables.compiler. Run :ConfigValidate and check your settings.")
    elseif p.explicit_cc then
      check(
        p.compiler,
        "Configured C compiler",
        "error",
        { "Used through CC by tree-sitter, CMake and the Unix sorter Makefile." }
      )
    elseif p.msvc then
      h.ok("C compiler — MSVC Build Tools (" .. p.msvc .. ")")
    else
      check(p.compiler, "C compiler", "error", {
        "Install a C compiler for parser builds. Windows also supports MSVC Build Tools.",
      }, compilers)
    end
    -- The CLI is a build prerequisite. Neovim can still load bundled and
    -- previously installed parsers without it. Match nvim-treesitter's minimum.
    local ts_why = {
      "To build parsers, install the tree-sitter CLI 0.26.1+ and a C compiler.",
      "Use a system package, `cargo install --locked tree-sitter-cli`, or a binary",
      "from https://github.com/tree-sitter/tree-sitter/releases. Avoid npm.",
    }
    local tv = p.ts and vim.version.parse(p.ts.version or "", { strict = false })
    if tv and not vim.version.ge(tv, { 0, 26, 1 }) then
      h.error(("tree-sitter CLI %s is older than 0.26.1"):format(tostring(tv)), ts_why)
    else
      check(p.ts, "tree-sitter CLI", "error", ts_why)
      if p.ts and vim.fn.exepath("tree-sitter"):find("node_modules", 1, true) then
        h.info("tree-sitter CLI comes from npm. Prefer a package-manager, cargo or release build.")
      end
    end
    check(p.curl, "curl", "warn", { "Used by nvim-treesitter to download parser sources." })
    check(p.tar, "tar", "warn", { "Used to unpack downloaded parser sources." })
  else
    h.info("Automatic parser builds are disabled or no parser languages are selected.")
  end
  if profile.downloads and not p.curl and (p.downloader or not parser_builds) then
    check(
      p.downloader,
      "Mason downloader",
      "warn",
      { "Needed for requested Mason package downloads." },
      tools.mason_downloaders()
    )
  end
  -- Windows: Mason needs a tar that accepts `--no-same-owner` and C:\ paths.
  -- Read-only. Never repair a stale cache as a side effect of a health check.
  if profile.downloads and vim.fn.has("win32") == 1 then
    local tar = vim.fn.exepath("tar")
    if require("config.windows_tar").is_system_tar(tar) then
      h.ok("tar for Mason: Windows bsdtar (" .. tar .. ")")
    else
      h.warn("tar for Mason: " .. (tar ~= "" and tar or "none") .. " (not Windows' bsdtar)", {
        'Mason installs that ship tarballs may fail with "unrecognized option',
        "`--no-same-owner'\". The shim switches to System32\\tar.exe when Mason",
        "loads (run :Mason, then re-check); or put C:\\Windows\\System32 before",
        "the other tool's directory in PATH.",
      })
    end
  end

  -- ── Runtime state directories (persistence must be writable) ──────────────
  h.start("Runtime state directories")
  local option_paths = require("config.util").option_paths
  check_state_dir("Swap directory ('directory')", option_paths(vim.o.directory)[1], {
    "Check the first entry in :set directory?. Neovim can try later entries.",
    "Without a writable swap directory, crash recovery is unavailable (E303).",
  })
  if vim.o.undofile then
    check_state_dir("Undo directory ('undodir')", option_paths(vim.o.undodir)[1], {
      "undofile is on, so persistent undo history is written here.",
    })
  else
    h.info("Persistent undo is off ('noundofile') — undodir not checked.")
  end

  -- ── Search & pickers ──────────────────────────────────────────────────────
  h.start("Search & pickers")
  check(p.rg, "ripgrep (rg)", "warn", {
    "Required for Telescope live grep and preferred for file searches.",
  })
  -- Debian/Ubuntu install fd as fdfind.
  check(p.fd, "fd", "warn", {
    "Used by file search when ripgrep is unavailable.",
    "Telescope can also use ripgrep or its platform fallback.",
  }, finders)

  -- ── Optional image previews ───────────────────────────────────────────────
  h.start("Optional image previews")
  require("config.images").health()

  -- ── C/C++ toolchain (this config's primary focus) ─────────────────────────
  h.start("C/C++ toolchain")
  if p.cpp then
    h.info("See the Mason section for selected C/C++ servers, formatters and adapters.")
    if not selected["clang-tidy"] then
      check(
        p.tidy,
        "clang-tidy",
        "warn",
        { "Optional standalone Clang-Tidy. clangd includes its own tidy support." }
      )
    end
  else
    h.info("C/C++ tools are not selected for automatic installation.")
  end

  h.start("Language runtimes")
  if profile.node then
    inventory.report_node(profile, p.node, p.have)
  else
    h.info("No Node-based tools are selected.")
  end
  if profile.needs_python then
    check_python(p.python, { "Selected Mason PyPI tools need Python 3 with venv/ensurepip." })
  end
  if p.explicit and type(p.explicit) ~= "string" then
    h.warn("Invalid tools.executables.python. Run :ConfigValidate and check your settings.")
  elseif p.explicit and not vim.tbl_contains(p.python, p.custom) then
    check_python(
      { p.custom },
      { "Configured interpreter for the optional runtime probe." },
      p.explicit
    )
    h.info(
      "The configured Python path is a runtime probe. Mason's PyPI installer independently resolves python/python3 on PATH."
    )
  end
  if selected["rust-analyzer"] then
    check(
      p.cargo,
      "cargo (Rust)",
      "warn",
      { "rust-analyzer runs cargo metadata. Install the Rust toolchain via rustup." }
    )
  else
    h.info("Rust language-server tooling is not selected.")
  end

  h.start("Dev & test tooling (optional)")
  if p.development then
    if not selected.luacheck then
      check(p.luacheck, "luacheck", "warn", { "make lint and the pre-commit hook use it." })
    end
    if not selected.stylua then
      check(p.stylua, "stylua", "warn", { "Lua formatting and make check use it." })
    end
    if selected.stylua or selected.luacheck then
      h.info("See the Mason section for selected development tools.")
    end
  else
    h.info("Lua config-development checks are not selected.")
  end

  h.start("Mason-managed servers / formatters / debug adapters")
  if intent_error then
    h.error("Cannot resolve selected tool requirements: " .. intent_error)
  elseif unavailable then
    h.warn(
      "Lazy tool declarations unavailable. Check startup errors in :messages.",
      { offline_help }
    )
  else
    if not mason_ok and #profile.items > 0 then
      h.warn("mason.nvim not loaded", { "Check the installation in :Lazy.", offline_help })
    end
    inventory.report(profile, p.have, p.python_ready)
  end

  h.start("Optional tooling skipped on this machine")
  -- The live inventory supersedes startup decisions about packages and LSP
  -- runtimes. Keep independent build and parser skips here.
  local skipped = tools.skipped()
  for name in pairs(skipped) do
    if vim.startswith(name, "Mason install: ") or vim.startswith(name, "LSP runtime: ") then
      skipped[name] = nil
    end
  end
  if not parser_builds then skipped["Treesitter automatic parser installation"] = nil end
  for name, reason in vim.spairs(skipped) do
    h.warn(name .. ": missing " .. reason)
  end
  if not next(skipped) then h.info("No other skipped build steps recorded.") end
end

return M
