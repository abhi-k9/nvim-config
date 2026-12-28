describe("health reports effective tool intent", function()
  local saved, handlers, messages, probed, tooling, install_missing, skipped
  local intent = require("config.tool_intent")
  local modules = { "mason", "mason-lspconfig", "mason-registry" }
  local declared, resolved
  local has, executable, exepath, system

  before_each(function()
    require("config.settings").reset()
    has, executable, exepath, system = vim.fn.has, vim.fn.executable, vim.fn.exepath, vim.system
    saved, handlers, messages, probed = {}, {}, {}, {}
    for _, name in ipairs(modules) do
      saved[name] = package.loaded[name]
    end
    package.loaded.mason = {}
    -- Exercise health at its input boundary. The profile fixtures cover
    -- resolving real plugin options through the installed manager.
    declared = {
      servers = { "lua_ls@3.13.5" },
      packages = { { "debugpy", condition = false } },
      parsers = {},
    }
    resolved = intent.resolved
    intent.resolved = function()
      return declared
    end
    tooling = require("config.tooling")
    install_missing, skipped = tooling.install_missing, tooling.skipped
    tooling.install_missing = function(name)
      probed[name] = true
      return { "tar" }
    end
    tooling.skipped = function()
      return { ["Mason install: lua-language-server"] = "old prerequisite" }
    end
    for _, level in ipairs({ "start", "info", "ok", "warn", "error" }) do
      handlers[level] = vim.health[level]
      vim.health[level] = function(message)
        messages[#messages + 1] = message
      end
    end
  end)

  after_each(function()
    vim.fn.has, vim.fn.executable, vim.fn.exepath, vim.system = has, executable, exepath, system
    require("config.settings").reset()
    intent.resolved = resolved
    for _, name in ipairs(modules) do
      package.loaded[name] = saved[name]
    end
    tooling.install_missing, tooling.skipped = install_missing, skipped
    for level, handler in pairs(handlers) do
      vim.health[level] = handler
    end
  end)

  it(
    "probes requested pinned identities, exposes disabled packages and retains missing-prerequisite reasons",
    function()
      require("config.health").check()
      assert.same({ ["lua-language-server"] = true }, probed)
      local report = table.concat(messages, "\n")
      assert.is_truthy(report:find("Intentionally disabled Mason package: debugpy", 1, true))
      assert.is_truthy(
        report:find(
          "Automatic parser builds are disabled or no parser languages are selected.",
          1,
          true
        )
      )
      assert.is_truthy(report:find("lua-language-server@3.13.5 — missing", 1, true))
      assert.is_truthy(report:find("Install blocked, missing tar", 1, true))
      assert.is_falsy(report:find("old prerequisite", 1, true))
      assert.is_truthy(report:find("Rust language-server tooling is not selected.", 1, true))
    end
  )

  it("accepts PowerShell for Mason downloads on Windows and skips disabled requirements", function()
    vim.fn.has = function(feature)
      if feature == "win32" then return 1 end
      return has(feature)
    end
    vim.fn.executable = function(bin)
      return bin == "pwsh" and 1 or 0
    end
    vim.system = function()
      return {
        wait = function()
          return { code = 0, signal = 0, stdout = "test" }
        end,
      }
    end
    require("config.health").check()
    assert.is_truthy(table.concat(messages, "\n"):find("Mason downloader — test (pwsh)", 1, true))
    declared.servers = {}
    messages = {}
    require("config.health").check()
    assert.is_falsy(table.concat(messages, "\n"):find("Mason downloader", 1, true))
  end)

  it("treats the legacy automatic parser opt-out as intentional disablement", function()
    local previous = vim.g.treesitter_auto_install
    vim.g.treesitter_auto_install = false
    declared.parsers = { "python" }
    local ok, err = pcall(function()
      require("config.health").check()
      assert.is_truthy(
        table
          .concat(messages, "\n")
          :find(
            "Automatic parser builds are disabled or no parser languages are selected.",
            1,
            true
          )
      )
    end)
    vim.g.treesitter_auto_install = previous
    assert.is_true(ok, tostring(err))
  end)

  it("reports custom server package identities from loaded registry metadata", function()
    package.loaded["mason-lspconfig"] = nil
    package.loaded["mason-registry"] = {
      is_installed = function()
        return false
      end,
      get_all_package_specs = function()
        return { { name = "dockerfile-language-server", neovim = { lspconfig = "dockerls" } } }
      end,
    }
    declared.servers = { "dockerls@0.14.1" }
    require("config.health").check()
    assert.same({ ["dockerfile-language-server"] = true }, probed)
    assert.is_nil(package.loaded["mason-lspconfig"])
  end)

  it("warns about an invalid compiler override when building parsers", function()
    declared.parsers = { "lua" }
    require("config.settings").configure({ tools = { executables = { compiler = 42 } } })
    local offline, auto = vim.g.nvim_offline, vim.g.treesitter_auto_install
    vim.g.nvim_offline, vim.g.treesitter_auto_install = false, true
    local ok, err = pcall(require("config.health").check)
    vim.g.nvim_offline, vim.g.treesitter_auto_install = offline, auto
    assert.is_true(ok, tostring(err))
    assert.is_truthy(table.concat(messages, "\n"):find("tools.executables.compiler", 1, true))
  end)

  it("reports a malformed Python override and continues checking other requirements", function()
    declared.packages = { "clang-format" }
    require("config.settings").configure({ tools = { executables = { python = { "private" } } } })
    require("config.health").check()
    local report = table.concat(messages, "\n")
    assert.is_truthy(report:find("tools.executables.python", 1, true))
    assert.is_falsy(report:find("private", 1, true))
    assert.is_truthy(report:find("clang-format — missing", 1, true))
  end)

  it("distinguishes a missing custom probe from a working Mason Python", function()
    declared.packages = { "clang-format" }
    require("config.settings").configure({ tools = { executables = { python = "custom-python" } } })
    vim.fn.executable = function(bin)
      return bin == "python3" and 1 or 0
    end
    vim.system = function()
      return {
        wait = function()
          return { code = 0, signal = 0, stdout = "Python 3.12.0" }
        end,
      }
    end
    require("config.health").check()
    local report = table.concat(messages, "\n")
    assert.is_truthy(report:find("Python 3 — Python 3.12.0 (python3)", 1, true))
    assert.is_truthy(report:find("custom-python", 1, true))
    assert.is_falsy(report:find("Python 3 not found (looked for: python3, python)", 1, true))
  end)

  it("bounds Python alias probes and continues from a shortcut to a working interpreter", function()
    declared.packages = { "debugpy" }
    vim.fn.has = function(feature)
      return feature == "win32" and 1 or has(feature)
    end
    vim.fn.executable = function(bin)
      return (bin == "python" or bin == "python3") and 1 or 0
    end
    vim.fn.exepath = function(bin)
      return "C:\\Users\\user\\AppData\\Local\\Microsoft\\wInDoWsApPs\\" .. bin .. ".exe"
    end
    local calls, imports, working = {}, {}, false
    vim.system = function(argv)
      local log = argv[2] == "-c" and imports or calls
      log[#log + 1] = argv[1]
      return {
        wait = function(_, timeout)
          assert.equals(1500, timeout)
          if working and argv[1] == "python" then
            return { code = 0, signal = 0, stderr = "Python 3.12.0" }
          end
          return { code = 9009 }
        end,
      }
    end
    require("config.health").check()
    assert.same({ "python3", "python" }, calls)
    assert.same({ "python", "python3" }, imports)
    assert.is_truthy(
      table.concat(messages, "\n"):find("execution alias is not a working interpreter", 1, true)
    )

    -- A Store-installed interpreter can use the same alias directory.
    working = true
    require("config.health").check()
    assert.same({ "python3", "python", "python3", "python" }, calls)
    assert.same({ "python", "python3", "python" }, imports)
    assert.is_truthy(table.concat(messages, "\n"):find("Python 3 — Python 3.12.0", 1, true))
  end)

  it("keeps reporting when a tool version probe times out or cannot spawn", function()
    vim.fn.executable = function(bin)
      return bin == "git" and 1 or 0
    end
    local waited
    vim.system = function(argv)
      assert.same({ "git", "--version" }, argv)
      return {
        wait = function(_, timeout)
          waited = timeout
          return { code = 124, stdout = "partial output" }
        end,
      }
    end
    require("config.health").check()
    assert.equals(1500, waited)
    assert.is_truthy(table.concat(messages, "\n"):find("found (version unknown)", 1, true))
    messages = {}
    local tried_git = false
    vim.system = function(argv)
      if vim.deep_equal(argv, { "git", "--version" }) then tried_git = true end
      error("process creation failed")
    end
    require("config.health").check()
    assert.is_true(tried_git)
    local report = table.concat(messages, "\n")
    assert.is_truthy(report:find("git — found (version unknown)", 1, true))
    assert.is_truthy(report:find("ripgrep (rg) not found on PATH", 1, true))
  end)
end)
