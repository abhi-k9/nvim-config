describe("Node prerequisites", function()
  local tools, saved, root, path, result, calls, available, sources, messages
  local plugins = require("config.plugin_spec")
  local prettier = "pkg:npm/%40fsouza/prettierd@0.29.0"
  local yaml = "pkg:npm/yaml-language-server@2.0.0"

  before_each(function()
    root = vim.fn.tempname() .. " space Ω"
    vim.fn.mkdir(root, "p")
    path = root .. "/node.exe"
    vim.fn.writefile({ "shim" }, path)
    saved = {
      registry = package.loaded["mason-registry"],
      installer = package.loaded["mason-tool-installer"],
      tooling = package.loaded["config.tooling"],
      executable = vim.fn.executable,
      exepath = vim.fn.exepath,
      system = vim.system,
      options = plugins.options,
      path = vim.env.PATH,
      health = {},
      offline = vim.g.nvim_offline,
    }
    package.loaded["config.tooling"] = nil
    tools = require("config.tooling")
    messages = {}
    for _, key in ipairs({ "ok", "info", "warn" }) do
      saved.health[key] = vim.health[key]
      vim.health[key] = function(msg)
        table.insert(messages, key .. " " .. msg)
      end
    end
    calls, available, result =
      {},
      { curl = true, node = true, npm = true },
      { code = 0, signal = 0, stdout = "v20.20.2\r\n" }
    sources = { prettierd = prettier, ["yaml-language-server"] = yaml }
    vim.fn.executable = function(bin)
      return available[bin] and 1 or 0
    end
    vim.fn.exepath = function(bin)
      return bin == "node" and available.node and path or ""
    end
    vim.system = function(argv, opts)
      table.insert(calls, { argv, opts.timeout })
      if not result then error("access denied") end
      return {
        wait = function()
          return result
        end,
      }
    end
    plugins.options = function()
      return {}
    end
    package.loaded["mason-registry"] = {
      get_package = function(name)
        return {
          spec = { source = { id = sources[name] } },
          get_install_path = function()
            return root
          end,
          get_receipt = function()
            return {
              or_else = function()
                return {
                  get_links = function()
                    return {}
                  end,
                }
              end,
            }
          end,
        }
      end,
      is_installed = function()
        return false
      end,
    }
  end)

  after_each(function()
    package.loaded["mason-registry"] = saved.registry
    package.loaded["mason-tool-installer"] = saved.installer
    package.loaded["config.tooling"] = saved.tooling
    plugins.options, vim.fn.executable, vim.fn.exepath, vim.system =
      saved.options, saved.executable, saved.exepath, saved.system
    for key, value in pairs(saved.health) do
      vim.health[key] = value
    end
    vim.env.PATH = saved.path
    vim.g.nvim_offline = saved.offline
    vim.fn.delete(root, "rf")
  end)

  local function configure(entries)
    local spec = dofile("tests/fixtures/mason_specs.lua").tools
    local opts
    package.loaded["mason-tool-installer"] = {
      supports_install_condition = true,
      setup = function(options)
        opts = options
      end,
    }
    spec.opts.ensure_installed = entries
    spec.config(nil, spec.opts)
    return function(i)
      local entry = opts.ensure_installed[i or 1]
      return entry.install_condition(entry[1])
    end
  end

  it(
    "declines only pending installs below the declared engine and shares one resolved probe",
    function()
      local pending = configure({ "prettierd", "yaml-language-server" })
      assert.equals(0, #calls)
      assert.is_false(pending())
      assert.is_false(pending(2))
      assert.same({ { { path, "--version" }, 1500 } }, calls)
      assert.matches("22.13.0", tools.skipped()["Mason install: yaml-language-server"], 1, true)
      result.stdout = "v24.0.0"
      vim.env.PATH = root
      assert.is_true(pending())
      assert.is_nil(tools.skipped()["Mason install: prettierd"])
      path = root .. "/node2.exe"
      vim.fn.writefile({ "shim" }, path)
      result.stdout = "v18.0.0"
      assert.is_false(pending())
      assert.equals(3, #calls)
    end
  )

  it("checks exact release boundaries including patch versions", function()
    for _, row in ipairs({
      { "pyright", "pyright@1.1.414", "13.99.0", "14.0.0" },
      { "bash-language-server", "bash-language-server@5.8.1", "19.9.0", "20.0.0" },
      { "prettierd", "%40fsouza/prettierd@0.29.0", "21.7.3", "22.0.0" },
      { "yaml-language-server", "yaml-language-server@2.0.0", "22.12.0", "22.13.0" },
      { "typescript-language-server", "typescript-language-server@6.1.0", "22.22.1", "22.22.2" },
    }) do
      sources[row[1]] = "pkg:npm/" .. row[2]
      result.stdout = row[3]
      assert.is_false(configure({ row[1] })())
      result.stdout = "v" .. row[4]
      assert.is_true(configure({ row[1] })())
    end
  end)

  it("uses the merged range for every install check on a package", function()
    local range = { "prettierd", version_range = "^0.28.0" }
    for _, entries in ipairs({ { range, "prettierd" }, { "prettierd", range } }) do
      local pending = configure(entries)
      assert.is_true(pending(1))
      assert.is_true(pending(2))
    end
    assert.equals(0, #calls)
    range.condition = false
    assert.is_false(configure({ "prettierd", range })(1))
  end)

  it("leaves ranges, older pins, user vetoes and unknown releases alone", function()
    assert.is_true(configure({ "prettierd@0.28.0" })())
    assert.is_true(configure({ { "prettierd", version_range = "^0.28.0" } })())
    assert.is_true(configure({ { "prettierd", version = "0.28" } })())
    assert.is_false(configure({
      {
        "prettierd",
        install_condition = function()
          return false
        end,
      },
    })())
    local pending = configure({ "prettierd" })
    sources.prettierd = prettier:gsub("0.29.0", "0.30.0")
    assert.is_true(pending())
    assert.equals(0, #calls)
    assert.is_false(configure({ "prettierd@0.29.0" })())
    assert.equals(1, #calls)
  end)

  it("does not infer incompatibility from a failed or ambiguous probe", function()
    for _, raw in ipairs({ "", "secret", "v18.0.0-rc.1", "v18.0.0+vendor", "v18.0.0\nsecret" }) do
      result.stdout = raw
      assert.is_true(configure({ "prettierd" })())
    end
    result.stdout = "v18.0.0"
    for _, code in ipairs({ 1, 124 }) do
      result.code = code
      assert.is_true(configure({ "prettierd" })())
    end
    result = nil
    assert.is_true(configure({ "prettierd" })())
    assert.equals(8, #calls)
  end)

  it("requires npm only for installs and respects custom npm sources", function()
    sources.custom = "pkg:npm/example@1.0.0"
    local pending = configure({ "prettierd", "custom", "bash-debug-adapter" })
    available.npm, available.unzip, available.pwsh = false, true, true
    assert.is_false(pending())
    assert.is_false(pending(2))
    assert.is_true(pending(3))
    assert.same({}, tools.runtime_missing("prettierd"))
    available.node, available.npm = false, true
    for i = 1, 3 do
      assert.is_false(pending(i))
    end
    assert.equals(0, #calls)
  end)

  local function report(packages)
    local health = require("config.health_tools")
    local profile = health.collect({ servers = {}, packages = packages })
    local probes = require("config.health_probes").new()
    local probe = probes.request("node")
    probes.run()
    messages = {}
    health.report_node(profile, probe, probes.have)
    health.report(profile, probes.have)
    return table.concat(messages, "\n")
  end

  it("gives the install command only after incompatible targets are addressed", function()
    local function check(version, ready)
      result.stdout = "v" .. version
      local text = report({ "prettierd" })
      local command = "prettierd — missing. Run :MasonInstall prettierd"
      if ready then
        assert.matches(command, text, 1, true)
      else
        assert.is_nil(text:find(command, 1, true), text)
        assert.matches(
          "Select Node.js >= 22.0.0 (found " .. version .. ") before installing",
          text,
          1,
          true
        )
      end
    end
    check("20.20.2", false)
    check("21.7.3", false)
    check("22.0.0", true)
    check("24.22.3", true)
    assert.equals(4, #calls)
  end)

  it("keeps unknown versions advisory and executable prerequisites separate", function()
    for _, code in ipairs({ 0, 1, 124 }) do
      result = { code = code, signal = 0, stdout = code == 0 and "private" or "v20.20.2" }
      local text = report({ "prettierd" })
      assert.matches("version unavailable", text)
      assert.matches("missing. Run :MasonInstall prettierd", text, 1, true)
      assert.is_nil(text:find("private"))
    end
    result = { code = 0, signal = 0, stdout = "v24.0.0" }
    for _, bin in ipairs({ "node", "npm" }) do
      available[bin] = false
      local text = report({ "prettierd" })
      assert.matches("After fixing prerequisites, run :MasonInstall prettierd", text, 1, true)
      available[bin] = true
    end
    assert.equals(4, #calls)
  end)

  it("preserves pins, ranges, unknown releases, opt-outs and user vetoes in health", function()
    assert.matches("Run :MasonInstall prettierd@0.28.0", report({ "prettierd@0.28.0" }), 1, true)
    assert.matches(
      "Run :MasonInstall prettierd",
      report({ { "prettierd", version_range = "^0.28" } }),
      1,
      true
    )
    local function veto()
      return false
    end
    local text =
      report({ { "prettierd", install_condition = veto }, { "pyright", condition = false } })
    assert.matches("Install blocked by install_condition", text, 1, true)
    assert.matches("disabled Mason package: pyright", text, 1, true)
    assert.is_nil(text:find(":MasonInstall"))
    sources.prettierd = "pkg:npm/%40fsouza/prettierd@0.30.0"
    assert.matches("missing. Run :MasonInstall prettierd", report({ "prettierd" }), 1, true)
  end)

  it(
    "qualifies multiple targets even with external commands and avoids online instructions offline",
    function()
      local resolve = vim.fn.exepath
      vim.fn.exepath = function(bin)
        if bin == "prettierd" then return root .. "/external" end
        return resolve(bin)
      end
      local list = { "prettierd", "yaml-language-server" }
      local text = report(list)
      assert.matches("External executable on PATH", text)
      assert.matches("before installing", text)
      assert.is_nil(text:find(". Run :MasonInstall", 1, true), text)
      assert.equals(1, #calls)
      result.stdout = "v24.0.0"
      vim.g.nvim_offline = true
      text = report(list)
      assert.matches(":ConfigHelp offline", text, 1, true)
      assert.is_nil(text:find(":MasonInstall", 1, true))
    end
  )

  it(
    "groups incompatible requirements, refreshes shims and keeps private output out of health",
    function()
      local list =
        { "prettierd", "yaml-language-server", { "pyright", condition = false }, "html-lsp" }
      local text = report(list)
      assert.matches(
        "warn Node.js 20.20.2.*prettierd >= 22.0.0, yaml%-language%-server >= 22.13.0",
        text
      )
      assert.matches("unknown or unsupported for html%-lsp", text)
      assert.matches("disabled Mason package: pyright", text)
      result.stdout = "v26.0.0"
      assert.matches("ok Node.js 26.0.0", report(list))
      result.stdout = "secret"
      text = report(list)
      assert.matches("version unavailable", text)
      assert.is_nil(text:find("secret"))
      assert.equals(3, #calls)
      available.node, available.npm = false, false
      text = report(list)
      assert.matches("Node.js missing on PATH", text)
      assert.matches("npm missing on PATH", text)
      assert.equals(3, #calls)
    end
  )

  it("reads the installed manifest at the package root independently of an update", function()
    local dir = root .. "/node_modules/@fsouza/prettierd"
    vim.fn.mkdir(dir, "p")
    package.loaded["mason-registry"].is_installed = function()
      return true
    end
    local function inspect(engine)
      vim.fn.writefile(
        { vim.json.encode({ name = "@fsouza/prettierd", engines = { node = engine } }) },
        dir .. "/package.json"
      )
      return report({ "prettierd" })
    end
    local text = inspect(">=16")
    assert.matches("Installed release meets its Node.js minimum", text, 1, true)
    assert.matches("before updating", text)
    local incompatible = inspect(">=24.1.2")
    assert.matches("Installed release requires Node.js >= 24.1.2", incompatible, 1, true)
    assert.is_nil(incompatible:find("prettierd — missing", 1, true))
    assert.matches("prettierd (installed) >= 16.0.0", text, 1, true)
    assert.matches("prettierd (target) >= 22.0.0", text, 1, true)
    assert.matches(
      "unknown or unsupported for prettierd (installed)",
      inspect("^16 || ^20"),
      1,
      true
    )
    assert.matches(
      "below declared requirements for prettierd (installed) >= 24.1.2",
      inspect(">=24.1.2"),
      1,
      true
    )
  end)
end)
