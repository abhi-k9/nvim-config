describe("workspace context inspection", function()
  local settings = require("config.settings")
  local module = require("config.workspace")
  local saved, clients, cwd, root, buf, current
  local optional = {
    "scoper",
    "neo-tree.sources.manager",
    "dap",
    "persistent-breakpoints",
    "persistent-breakpoints.api",
  }
  before_each(function()
    settings.reset()
    cwd, current = vim.fn.getcwd(-1, -1), vim.api.nvim_get_current_win()
    root = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(root .. "/local", "p")
    vim.cmd.cd(root)
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_buf_set_name(buf, root .. "/source.cpp")
    saved = {}
    for _, name in ipairs(optional) do
      saved[name] = package.loaded[name]
      package.loaded[name] = nil
    end
    clients = vim.lsp.get_clients
    vim.lsp.get_clients = function()
      return {}
    end
  end)
  after_each(function()
    for _, name in ipairs(optional) do
      package.loaded[name] = saved[name]
    end
    vim.lsp.get_clients = clients
    settings.reset()
    vim.cmd.cd(cwd)
    vim.api.nvim_buf_delete(buf, { force = true })
    vim.fn.delete(root, "rf")
  end)
  it("checks the swap path before reporting active recovery", function()
    local swapname = vim.fn.swapname
    local path = root .. "/missing.swp"
    -- Keep this portable. Windows can prevent renaming an editor's open swap.
    vim.fn.swapname = function(id)
      if id == buf then return path end
      return swapname(id)
    end
    local ok, result = pcall(module.snapshot, current)
    vim.fn.swapname = swapname
    assert.is_true(ok, tostring(result))
    assert.is_nil(result.recovery:find("swap active", 1, true))
    assert.is_truthy(result.recovery:find("swap path unavailable", 1, true))
  end)
  it("keeps global, tab and window directories separate without loading plugins", function()
    vim.cmd.lcd(root .. "/local")
    local data = module.snapshot(current)
    assert.equals(root, data.global_cwd)
    assert.equals(root .. "/local", data.window_cwd)
    assert.equals(root, data.project_root)
    assert.equals("not loaded", data.neotree)
    assert.equals("not loaded", data.dap)
    assert.is_nil(package.loaded.scoper)
    assert.is_nil(package.loaded.dap)
    assert.is_nil(package.loaded["persistent-breakpoints"])
    assert.is_nil(package.loaded["persistent-breakpoints.api"])
    assert.is_nil(data.breakpoint_profile)
    assert.equals(root, vim.fn.getcwd(-1, -1))
  end)
  it("keeps breakpoint records and profile lookup failures out of the report", function()
    local calls = 0
    package.loaded["persistent-breakpoints.api"] = {
      active_profile = function()
        return nil, "private project path"
      end,
      snapshot = function()
        calls = calls + 1
        error("must not capture signs")
      end,
    }
    local report = table.concat(module.lines(module.snapshot(current)), "\n")
    assert.matches("Breakpoint profile: unavailable", report)
    assert.is_nil(report:find("private project path", 1, true))
    assert.equals(0, calls)
  end)
  it("passes a decoded local file URI to Scoper exactly once", function()
    local file = root .. "/literal # %23 [1].cpp"
    vim.api.nvim_buf_set_name(buf, vim.uri.from_fname(file))
    local checked
    package.loaded.scoper = {
      status_snapshot = function()
        return { root = root, enabled = true }
      end,
      explain = function(path)
        checked = path
        return { matched = true }
      end,
    }
    local result = module.snapshot(current)
    assert.is_nil(result.membership_error)
    assert.equals(file, vim.fs.normalize(checked, { plain = true }))
  end)
  it("uses one public scope snapshot for all three search actions and the status report", function()
    settings.configure({ search = { root = "scope" } })
    local reads = 0
    local function snapshot()
      reads = reads + 1
      return { root = root .. "/local", scope = "api", enabled = false }
    end
    package.loaded.scoper = { snapshot = snapshot, status_snapshot = snapshot }
    local data = module.snapshot(current)
    assert.same(
      { { actions = "Find, Grep, Replace", policy = "scope", path = data.scope.root } },
      data.search_roots
    )
    assert.equals(1, reads)
    assert.equals(data.scope.root, require("config.search").root("find"))
    assert.equals(2, reads)
  end)

  it(
    "flags a stale Scoper project without changing it or mistaking a local cwd for a switch",
    function()
      package.loaded.scoper = {
        status_snapshot = function()
          return { root = root, scope = "api", enabled = false }
        end,
      }
      local function report()
        return table.concat(module.lines(module.snapshot(current)), "\n")
      end
      local hint = "Configured and active Scoper roots differ"
      vim.cmd.tcd(root .. "/local")
      assert.is_nil(report():find(hint, 1, true))
      vim.cmd.cd(root .. "/local")
      assert.is_truthy(report():find(hint, 1, true))
      assert.equals(root .. "/local", vim.fs.normalize(vim.fn.getcwd(-1, -1)))
      assert.equals(root, module.snapshot(current).scope.root)
    end
  )
  it("distinguishes an exit notification from removal of a stalled Scoper client", function()
    local client = { id = 42, phase = "exit sent", registered = true }
    local restart = { state = "stalled", clients = { client } }
    package.loaded.scoper = {
      status_snapshot = function()
        return { root = root, scope = "api", lsp = { restart = restart } }
      end,
    }
    local function report()
      return table.concat(module.lines(module.snapshot(current)), "\n")
    end
    local waiting = report()
    assert.is_truthy(waiting:find("clangd restart: stalled", 1, true))
    assert.is_truthy(waiting:find("Client #42 · exit sent · registered", 1, true))
    assert.is_truthy(waiting:find("retrying :ScoperLspReload after exit", 1, true))
    client.phase, client.registered, restart.state = "process exited", false, "attached"
    local done = report()
    assert.is_truthy(done:find("Client #42 · process exited · removed", 1, true))
    assert.is_nil(done:find("retrying :ScoperLspReload", 1, true))
  end)

  it("reads an inactive source window's cwd and launch root from another tab", function()
    vim.cmd.lcd(root .. "/local")
    vim.cmd.tabnew()
    local other_tab = vim.api.nvim_get_current_tabpage()
    vim.api.nvim_cmd({ cmd = "lcd", args = { root }, mods = { noautocmd = true } }, {})
    local data = module.snapshot(current)
    vim.cmd.tabclose()
    assert.is_false(vim.api.nvim_tabpage_is_valid(other_tab))
    assert.equals(root .. "/local", data.window_cwd)
    assert.equals(root .. "/local", data.debug_root)
    assert.equals(root .. "/local/.vscode/launch.json", data.launch_file)
  end)
  it(
    "shows existing roots and launch facts without evaluating launch callbacks or dumping secrets",
    function()
      package.loaded.scoper = {
        status_snapshot = function()
          return {
            root = root,
            scope = "api",
            enabled = false,
            database = "build/commands.json",
            lsp = { selection = { path = root .. "/build/commands.json" }, freshness = "ready" },
          }
        end,
      }
      package.loaded["neo-tree.sources.manager"] = {
        get_state_for_window = function(win)
          if win == current then return { name = "filesystem", path = root .. "/local" } end
        end,
      }
      vim.lsp.get_clients = function()
        return { { name = "clangd", root_dir = root .. "/lsp" } }
      end
      package.loaded.dap = {
        session = function()
          return {
            config = {
              name = "Native",
              type = "codelldb",
              cwd = root,
              program = function()
                error("must not execute")
              end,
              env = { TOKEN = "DO-NOT-PRINT" },
            },
          }
        end,
      }
      local data = module.snapshot(current)
      local text = table.concat(module.lines(data), "\n")
      assert.is_truthy(text:find("filter OFF", 1, true))
      assert.is_truthy(text:find(root .. "/build/commands.json", 1, true))
      assert.is_truthy(text:find(root .. "/lsp", 1, true))
      assert.is_truthy(text:find("computed at launch", 1, true))
      assert.is_nil(text:find("DO-NOT-PRINT", 1, true))
    end
  )
  it("explains the source file's scope when refreshed from another window", function()
    package.loaded.scoper = {
      status_snapshot = function()
        return { root = root, scope = "api", enabled = true }
      end,
      explain = function(path)
        assert.equals(current, vim.api.nvim_get_current_win())
        assert.equals(vim.api.nvim_buf_get_name(buf), path)
        return { matched = false, include = ".", exclude = "**/source.cpp", relative = "source.cpp" }
      end,
    }
    vim.cmd.new()
    local report = module.lines(module.snapshot(current, buf))
    local scratch = module.snapshot()
    vim.cmd.close()
    assert.is_truthy(
      vim.tbl_contains(
        report,
        "  Source file: out of scope (include ., exclude **/source.cpp on source.cpp)"
      )
    )
    assert.is_nil(scratch.membership)
    assert.is_nil(scratch.membership_error)
    package.loaded.scoper.explain = function()
      error("rule unavailable")
    end
    local lines = table.concat(module.lines(module.snapshot(current)), "\n")
    assert.is_truthy(lines:find("rule unavailable", 1, true))
    assert.is_truthy(lines:find("api (filter ON)", 1, true))
  end)
  it("reports preparation progress and suggests recovery without printing argv", function()
    local lsp = {
      selection = { ambiguous = true, reason = "multiple databases" },
      worker = { outcome = "running", ms = 450 },
      freshness = "pending",
      effective = { "private-argument" },
    }
    package.loaded.scoper = {
      status_snapshot = function()
        return { root = root, scope = "cpp", enabled = true, unsaved = true, lsp = lsp }
      end,
    }
    local lines = table.concat(module.lines(module.snapshot()), "\n")
    for _, label in ipairs({
      "Unsaved scope edits",
      "Worker: running (450 ms)",
      "multiple databases",
      "b in :ScoperShow",
    }) do
      assert.is_truthy(lines:find(label, 1, true), label)
    end
    assert.is_nil(lines:find("private-argument", 1, true))
    lsp.selection, lsp.freshness, lsp.kept, lsp.total = {}, "stale", 5, 17
    lines = table.concat(module.lines(module.snapshot()), "\n")
    assert.is_truthy(lines:find("stale (5/17 entries)", 1, true))
    assert.is_truthy(lines:find(":ScoperLspReload", 1, true))
  end)

  it("respects an explicit project root over a deferred Scoper resolver", function()
    local calls = 0
    local function resolve()
      calls = calls + 1
      return root
    end
    settings.configure({ scoper = { project = { root = resolve } } })
    assert.equals("computed on invocation", module.snapshot(current, buf, true).project_error)
    settings.configure({ project = { root = "local" } })
    assert.equals(root .. "/local", module.snapshot(current, buf, true).project_root)
    assert.equals(0, calls)
  end)

  it("reports disabled launch files and isolates resolver failures", function()
    settings.configure({
      debug = { launch_file = false },
      project = {
        root = function()
          error("bad root policy")
        end,
      },
    })
    local text = table.concat(module.lines(module.snapshot(current)), "\n")
    assert.is_truthy(text:find("bad root policy", 1, true))
    assert.is_truthy(text:find("Launch file: disabled", 1, true))
    assert.is_truthy(text:find("Language servers", 1, true))
  end)
  it("reports incomplete plugins and isolates failing status APIs", function()
    for _, name in ipairs(optional) do
      package.loaded[name] = true
    end
    local text = table.concat(module.lines(module.snapshot(current)), "\n")
    assert.is_truthy(text:find("Neo-tree: status API unavailable", 1, true))
    assert.is_truthy(text:find("Scoper: status API unavailable", 1, true))
    assert.is_truthy(text:find("Debugger: status API unavailable", 1, true))
    package.loaded.scoper = {
      status_snapshot = function()
        return true
      end,
    }
    package.loaded.dap = {
      session = function()
        error("session unavailable")
      end,
    }
    package.loaded["neo-tree.sources.manager"] = {
      get_state_for_window = function()
        error("tree unavailable")
      end,
    }
    text = table.concat(module.lines(module.snapshot(current)), "\n")
    assert.is_truthy(text:find("status snapshot unavailable", 1, true))
    assert.is_truthy(text:find("session unavailable", 1, true))
    assert.is_truthy(text:find("tree unavailable", 1, true))
    assert.is_truthy(text:find("Language servers", 1, true))
  end)
  it("refreshes the source window instead of reporting the report buffer", function()
    local view = module.show(current)
    vim.api.nvim_win_call(current, function()
      vim.cmd.lcd(root .. "/local")
    end)
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(view.buf, "n")) do
      if mapping.lhs == "r" then
        mapping.callback()
        break
      end
    end
    local active = vim.api.nvim_get_current_win()
    local report = vim.api.nvim_win_get_buf(active)
    local text = table.concat(vim.api.nvim_buf_get_lines(report, 0, -1, false), "\n")
    assert.is_truthy(text:find(root .. "/source.cpp", 1, true))
    assert.is_truthy(text:find("Window cwd: " .. root .. "/local", 1, true))
    vim.api.nvim_win_close(active, true)
  end)
  it("evaluates buffer-aware status and launch resolvers in the original window", function()
    settings.configure({
      debug = {
        launch_file = function(_, source)
          assert.equals(buf, source)
          return "launch.json"
        end,
      },
    })
    package.loaded.scoper = {
      status_snapshot = function()
        assert.equals(buf, vim.api.nvim_get_current_buf())
        return { root = root }
      end,
    }
    local view = require("config.readonly").open({ "Another reference" })
    local data = module.snapshot(current)
    view.close()
    assert.is_nil(data.launch_error)
    assert.is_nil(data.scope_error)
    assert.equals(root .. "/launch.json", data.launch_file)
    assert.equals(root, data.scope.root)
  end)
end)

describe("workspace reports across tabs", function()
  local api, root, tabs = vim.api

  after_each(function()
    for i = #tabs, 1, -1 do
      if api.nvim_tabpage_is_valid(tabs[i]) then
        api.nvim_set_current_tabpage(tabs[i])
        vim.cmd("Neotree close")
        vim.cmd("tabclose!")
      end
    end
    vim.fn.delete(root, "rf")
  end)

  it("reads the source tab's real sidebar without switching the user's focus", function()
    tabs, root = {}, vim.fn.tempname()
    local function open(name)
      local path = root .. "/" .. name
      vim.fn.mkdir(path, "p")
      vim.fn.writefile({ name }, path .. "/" .. name .. ".txt")
      vim.cmd.tabnew()
      tabs[#tabs + 1] = api.nvim_get_current_tabpage()
      local win = api.nvim_get_current_win()
      require("neo-tree.command").execute({
        source = "filesystem",
        action = "show",
        position = "left",
        dir = path,
        reveal = false,
      })
      assert.is_true(vim.wait(3000, function()
        for _, w in ipairs(api.nvim_tabpage_list_wins(0)) do
          local b = api.nvim_win_get_buf(w)
          if vim.bo[b].filetype == "neo-tree" then
            local lines = api.nvim_buf_get_lines(b, 0, -1, false)
            return table.concat(lines, "\n"):find(name .. ".txt", 1, true) ~= nil
          end
        end
      end))
      return win
    end
    local source = open("source")
    local focused = open("other")
    local data = require("config.workspace").snapshot(source, nil, true)
    assert.equals(focused, api.nvim_get_current_win())
    assert.equals(1, #data.trees)
    assert.equals(vim.uv.fs_realpath(root .. "/source"), vim.uv.fs_realpath(data.trees[1].root))
  end)
end)
