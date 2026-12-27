describe("settings inspection commands", function()
  local settings = require("config.settings")
  local root, cwd, previous

  before_each(function()
    settings.reset()
    previous = vim.g.config_local_file
    vim.g.config_local_file = nil
    cwd = vim.fn.getcwd(-1, -1)
    root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/app/sub", "p")
  end)

  after_each(function()
    settings.reset()
    vim.g.config_local_file = previous
    vim.cmd.cd(cwd)
    vim.fn.delete(root, "rf")
  end)

  local function report(command)
    local owner = vim.api.nvim_get_current_win()
    vim.cmd(command)
    local buf = vim.api.nvim_get_current_buf()
    local contents = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
    assert.is_false(vim.bo[buf].modifiable)
    vim.api.nvim_feedkeys("q", "x", false)
    assert.equals(owner, vim.api.nvim_get_current_win())
    assert.is_false(vim.api.nvim_buf_is_valid(buf))
    return contents
  end

  local function contains(contents, text)
    assert.is_truthy(contents:find(text, 1, true), text .. " missing from\n" .. contents)
  end

  it("suggests the host key without changing the save policy", function()
    vim.fn.writefile({ '{"editing":{"trim_whitespce":false}}' }, root .. "/local.json")
    settings.bootstrap(root)
    local result = report("ConfigValidate")
    contains(result, "local.json (loaded)")
    contains(result, "editing.trim_whitespce")
    contains(result, "Did you mean editing.trim_whitespace?")
    assert.is_true(settings.get("editing.trim_whitespace", true))
    local info = report("ConfigInfo editing.trim_whitespace")
    contains(info, "editing.trim_whitespace = true  [default | write]")
    assert.is_nil(info:find("editing.format_on_save", 1, true))
    assert.is_true(
      vim.tbl_contains(
        vim.fn.getcompletion("ConfigInfo editing.trim", "cmdline"),
        "editing.trim_whitespace"
      )
    )
  end)

  it("respects auto-selection without reloading trusted Lua or parsing shadowed JSON", function()
    vim.fn.writefile({ "return { editing = { trim_whitespace = false } }" }, root .. "/local.lua")
    vim.fn.writefile({ "invalid" }, root .. "/local.json")
    settings.bootstrap(root)
    vim.fn.writefile({ "error('do not reload')" }, root .. "/local.lua")
    local info = report("ConfigInfo editing")
    contains(info, "local.json is shadowed by local.lua")
    contains(info, "editing.trim_whitespace = false (disabled)  [local.lua, default true")
    settings.reset()
    vim.g.config_local_file = false
    settings.bootstrap(root)
    contains(report("ConfigValidate"), "machine (disabled)")
    assert.is_nil(report("ConfigInfo"):find("shadowed", 1, true))
  end)

  it("distinguishes missing and broken files without including error text", function()
    settings.bootstrap(root)
    contains(report("ConfigInfo"), "local.json (missing)")
    settings.reset()
    vim.fn.writefile({ "error('SYNTHETIC_SECRET')" }, root .. "/local.lua")
    vim.fn.writefile({ '{"ui":{"icons":false}}' }, root .. "/local.json")
    local notify = vim.notify
    vim.notify = function() end
    local ok = pcall(settings.bootstrap, root)
    vim.notify = notify
    assert.is_true(ok)
    local info = report("ConfigValidate")
    contains(info, "local.lua (failed)")
    contains(info, "shadowed")
    assert.is_nil(info:find("SYNTHETIC_SECRET"))
    assert.is_nil(settings.get("ui.icons"))
  end)

  it(
    "reports the same alternate search priority as the picker, including false and empty lists",
    function()
      local search = require("config.search")
      settings.configure({ search = { hidden = false, follow_links = true, exclude_dirs = {} } })
      local function check(hidden, via)
        local info = report("ConfigInfo search.alternate")
        local policy = search.visibility("alternate", "find")
        assert.equals(hidden, policy.hidden)
        contains(
          info,
          "search.alternate.hidden = "
            .. (hidden and "true" or "false (disabled)")
            .. "  [machine"
            .. via
            .. ", default"
        )
        assert.is_true(policy.follow_links)
        contains(info, "follow_links = true  [machine via search.follow_links")
        assert.same({}, policy.exclude_dirs)
        contains(info, "exclude_dirs = []  [machine via search.exclude_dirs")
      end
      check(false, " via search.hidden")
      settings.configure({ search = { fzf = { hidden = true } } })
      check(true, " via search.fzf.hidden")
      settings.configure({ search = { alternate = { hidden = false } } })
      check(false, "")
    end
  )

  it("reports only matching global roots in order, even under lcd", function()
    vim.fn.writefile(
      { '{"search":{"root":"scope","hidden":true},"editing":{"format_on_save":true}}' },
      root .. "/local.json"
    )
    settings.bootstrap(root)
    settings.for_project(
      root .. "/app",
      { search = { fzf = { hidden = false } }, editing = { trim_whitespace = false } }
    )
    settings.for_project(
      root,
      { search = { root = "file" }, editing = { trim_whitespace = false } }
    )
    settings.for_project(root .. "/other", { editing = { format_on_save = "unrelated" } })
    vim.cmd.cd(root .. "/app/sub")
    vim.cmd.lcd(root)
    local info = report("ConfigInfo")
    contains(info, "project 1 (../..) → project 2 (..)")
    contains(info, "editing.trim_whitespace = false (disabled)  [project 2 (..)")
    contains(info, "editing.format_on_save = true  [local.json")
    contains(info, "search.grep_root = file  [project 1 (../..) via search.root")
    contains(
      info,
      "search.alternate.hidden = false (disabled)  [project 2 (..) via search.fzf.hidden"
    )
    contains(info, "active layers) — 0")
    vim.cmd.cd(cwd)
    contains(report("ConfigInfo search.grep_root"), "scope  [local.json via search.root")
    settings.for_project(root .. "/app", { editing = {} })
    vim.cmd.cd(root .. "/app")
    contains(report("ConfigInfo editing"), "editing.format_on_save = false  [default")
  end)

  it(
    "drops replaced owners while retaining dictionary contributions and explicit toggles",
    function()
      settings.configure({
        editing = { prose_undo = false },
        tools = {
          executables = { custom = "hidden" },
        },
      })
      settings.for_project(
        root,
        { editing = { prose_undo = { enabled = true } }, tools = { executables = {} } }
      )
      settings.for_project(root .. "/app", {
        editing = { prose_undo = { chars = { "!" } } },
        tools = { executables = { compiler = "cc" } },
      })
      vim.cmd.cd(root .. "/app")
      local info = report("ConfigInfo")
      contains(info, "editing.prose_undo = {2 keys}  [project 1 (..) + project 2 (.)")
      contains(info, "editing.prose_undo.enabled = true  [project 1 (..)")
      contains(info, "tools.executables = {1 key}  [project 2 (.)")
      vim.cmd.cd(cwd)
      contains(
        report("ConfigInfo editing.prose_undo.enabled"),
        "false (disabled)  [machine via editing.prose_undo"
      )
    end
  )

  it("distinguishes empty arrays, objects, null and false in an explicit file", function()
    local file = root .. "/SYNTHETIC_SECRET.json"
    vim.fn.writefile({
      '{"tools":{"parsers":[],"executables":{}},"ui":{"icons":null},"sessions":{"min_tabs":false}}',
    }, file)
    vim.g.config_local_file = file
    settings.bootstrap(root)
    local info = report("ConfigInfo")
    contains(info, "custom JSON (loaded)")
    contains(info, "tools.parsers = []")
    contains(info, "tools.executables = {}")
    contains(info, "ui.icons = null")
    contains(info, "ui.icons — expected boolean")
    contains(info, "sessions.min_tabs = false (disabled)")
    assert.is_nil(info:find("SYNTHETIC_SECRET"))
    assert.equals(vim.NIL, settings.get("ui.icons", true))
    assert.is_false(vim.islist(settings.get("tools.executables")))
  end)

  it("checks nested host fields, list entries, aliases, obsolete keys and thresholds", function()
    settings.configure({
      big_file = { recovery = "sometimes" },
      images = { timeout_ms = 1.5, fallback = "SYNTHETIC_SECRET" },
      search = { alternate = { hidden = true }, fzf = { hidden = false }, exclude_dirs = { "a/b" } },
      editing = { prose_undo = { chars = { ".." }, filetyps = {} } },
      explorer = { scope_markers = { debounce_ms = -1 } },
      tools = { servers = { "lua_ls@1" }, packages = { "lua-language-server@2" } },
      retention = { log_max_bytes = math.huge },
      debug = { controls_lifecycle_fix = true },
      lsp = { python = { type_checking = "typo" } },
      sessions = { min_files = 0, suppressed_dirs = { "" } },
      options = { shiftwidth = false },
      unknown_section = { private = "SYNTHETIC_SECRET" },
    })
    local result = report("ConfigValidate")
    for _, text in ipairs({
      "big_file.recovery — expected never|on_edit|always",
      "images.timeout_ms",
      "external|notify",
      "shadowed by search.alternate.hidden",
      "search.exclude_dirs",
      "editing.prose_undo.chars",
      "Did you mean editing.prose_undo.filetypes?",
      "explorer.scope_markers.debounce_ms",
      "conflicting version requirements with tools.servers[1]",
      "retention.log_max_bytes",
      "debug.controls_lifecycle_fix — obsolete",
      "lsp.python.type_checking",
      "sessions.min_files",
      "sessions.suppressed_dirs",
      "options.shiftwidth",
      "unknown setting",
    }) do
      contains(result, text)
    end
    assert.is_nil(result:find("SYNTHETIC_SECRET"))
  end)

  it("leaves extension points private and callbacks dormant", function()
    local calls = 0
    local function trap()
      calls = calls + 1
      return "SYNTHETIC_SECRET"
    end
    local secret = "SYNTHETIC_SECRET"
    local opts = setmetatable({ env = { token = secret } }, { __index = trap, __tostring = trap })
    settings.configure({
      globals = { secret_name = secret },
      plugins = { { "demo/plugin", opts = trap, init = trap, config = trap } },
      tools = {
        servers = { "lua_ls@1" },
        packages = {
          { "lua-language-server@2", condition = trap },
          { "demo", condition = false },
          { "demo@1", install_condition = trap },
        },
        executables = { demo = secret },
        formatters = { demo = { "unknown" } },
      },
      scoper = { project = { root = trap }, lsp = { query_drivers = { secret } }, extra = opts },
      search = { root = trap },
      lsp = { servers = { demo = opts, lua_ls = false } },
      debug = {
        configure = trap,
        adapters = { secret_adapter = trap },
        configurations = {
          demo = { opts },
        },
      },
      sessions = { suppress = trap },
      editing = { trim_whitespace = trap },
      terminal = { shell = secret },
    })
    local info = report("ConfigInfo")
    contains(info, "active layers) — 0")
    contains(info, "editing.trim_whitespace = <callback, not run>")
    for _, text in ipairs({
      secret,
      "secret_name",
      "secret_adapter",
      "demo/plugin",
      "query_drivers",
    }) do
      assert.is_nil(info:find(text, 1, true))
    end
    assert.equals(0, calls)
    assert.equals(trap, settings.get("editing.trim_whitespace"))
  end)

  it(
    "can inspect without Lazy or optional providers, and loads nothing for registration",
    function()
      local result = vim
        .system({ vim.v.progpath, "--headless", "--noplugin", "-u", "NONE", "-l", "-" }, {
          text = true,
          stdin = [[
        vim.opt.rtp:prepend(vim.fn.getcwd())
        require("config.commands")
        assert(not package.loaded["config.settings_report"] and not package.loaded["config.settings_schema"])
        for _,cmd in ipairs({"ConfigValidate", "ConfigInfo"}) do
          vim.cmd(cmd)
          assert(not vim.bo.modifiable)
          vim.cmd.close()
        end
        for _,name in ipairs({"lazy","mason-registry","mason-lspconfig","scoper","dap","telescope"}) do
          assert(not package.loaded[name], name)
        end
      ]],
        })
        :wait(5000)
      assert.equals(0, result.signal, result.stderr)
      assert.equals(0, result.code, result.stderr)
    end
  )

  it("keeps shipped profiles and literal host settings in the inventory", function()
    for _, ext in ipairs({ "lua", "json" }) do
      local name = "local." .. ext
      local path = root .. "/" .. name
      assert(vim.uv.fs_copyfile("docs/templates/nvim/" .. name .. ".example", path))
      assert(settings.load(path))
      contains(report("ConfigValidate"), "active layers) — 0")
    end
    -- Dynamic aliases, backend profiles and open plugin keys have dedicated
    -- tests above. Catch new literal readers and changed scalar defaults.
    local schema = require("config.settings_schema")
    for _, file in ipairs(vim.fn.glob("lua/**/*.lua", false, true)) do
      local source =
        table.concat(vim.fn.readfile(file), "\n"):gsub('require%("config.settings"%)', "settings")
      for _, reader in ipairs({
        "[sS]ettings%.get",
        "[sS]ettings%.limit",
        "[sS]ettings%.boolean",
        "[sS]ettings%.string_list",
        "%f[%w]setting",
      }) do
        for key, tail in source:gmatch(reader .. '%(%s*"([%w_%.]+)"([^%)]*)') do
          if not key:match("%.$") then
            local path = key:gsub("^lsp%.servers%..+$", "lsp.servers")
            local field = schema.fields[path]
            assert.is_truthy(field or schema.children[path], file .. " reads undocumented " .. key)
            local default = tail:match("^,%s*(%a+)")
            if field and (default == "true" or default == "false") then
              assert.equals(default == "true", field.default, key)
            elseif field then
              local number = tail:match("^,%s*(%d+)%s*[,]") or tail:match("^,%s*(%d+)%s*$")
              local literal = tail:match('^,%s*"([^"]+)"%s*$')
              if number or literal then
                assert.equals(tonumber(number) or literal, field.default, key)
              end
            end
          end
        end
      end
    end
  end)
end)
