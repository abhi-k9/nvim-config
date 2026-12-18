local api = vim.api
local settings = require("config.settings")

local function has(report, expected)
  assert.is_truthy(report:find(expected, 1, true), expected .. " missing from\n" .. report)
end

local function contents()
  assert.is_false(vim.bo.modifiable)
  return table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
end

local function report(command)
  local win = api.nvim_get_current_win()
  vim.cmd(command or "FormatInfo")
  local text = contents()
  vim.fn.maparg("q", "n", false, true).callback()
  assert.equals(win, api.nvim_get_current_win())
  return text
end

describe("inspection of formatting decisions", function()
  local buf, win, dir, path, pause, ids, log
  local function ft(name)
    api.nvim_cmd(
      { cmd = "setlocal", args = { "filetype=" .. name }, mods = { noautocmd = true } },
      {}
    )
  end
  before_each(function()
    settings.reset()
    dir, path, pause, ids, log =
      vim.fn.tempname(), vim.env.PATH, vim.g.disable_autoformat, {}, vim.env.FORMAT_TEST_LOG
    vim.fn.mkdir(dir .. "/src", "p")
    vim.cmd.tabnew()
    buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
    api.nvim_buf_set_name(buf, dir .. "/src/draft")
    ft("lua")
    api.nvim_buf_set_lines(buf, 0, -1, false, { "draft  " })
    vim.g.disable_autoformat = nil
  end)
  after_each(function()
    vim.env.PATH, vim.g.disable_autoformat, vim.env.FORMAT_TEST_LOG = path, pause, log
    for _, id in ipairs(ids) do
      local client = vim.lsp.get_client_by_id(id)
      if client then client:stop(true) end
    end
    settings.reset()
    vim.cmd("tabclose!")
    if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    vim.fn.delete(dir, "rf")
  end)

  it("does not load Conform or evaluate a custom Lazy options function", function()
    assert.is_nil(package.loaded.conform)
    local tick = api.nvim_buf_get_changedtick(buf)
    local spec = require("config.plugin_spec").find("conform.nvim")
    local previous = rawget(spec, "opts")
    local calls = 0
    spec.opts = function()
      calls = calls + 1
      error("private")
    end
    local ok, result = pcall(report)
    spec.opts = previous
    assert(ok, result)
    has(result, "custom Lazy options")
    assert.equals(0, calls)
    has(report(), "not loaded, preview only")
    has(report("WorkspaceInfo"), "stylua")
    vim.cmd.ConfigHelp("formatting")
    assert.equals("## Inspect formatting for this file", api.nvim_get_current_line())
    api.nvim_feedkeys("q", "mx", false)
    assert.equals(win, api.nvim_get_current_win())
    assert.is_nil(package.loaded.conform)
    assert.equals(tick, api.nvim_buf_get_changedtick(buf))
    assert.is_true(vim.bo.modified)
    assert.is_nil(vim.uv.fs_stat(dir .. "/src/draft"))
  end)

  it("keeps disabled integrations absent even during a refresh", function()
    local child = vim
      .system({ vim.v.progpath, "--headless", "--noplugin", "-u", "NONE", "-l", "-" }, {
        text = true,
        stdin = [[
        vim.opt.rtp:prepend(vim.fn.getcwd())
        local calls=0
        local function trap() calls=calls+1; return vim.fn.getcwd() end
        require("config.settings").configure({
          project={root=trap}, debug={root=trap,launch_file=trap},
          lsp={servers={clangd=false}},
        })
        require("config.commands")
        vim.bo.filetype="cpp"
        for _,cmd in ipairs({"FormatInfo", "WorkspaceInfo"}) do
          vim.cmd(cmd)
          vim.fn.maparg("r","n",false,true).callback()
          local report=table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false),"\n")
          assert(report:find("Conform disabled or missing",1,true),report)
          if cmd=="WorkspaceInfo" then
            assert(report:find("automatic activation disabled",1,true),report)
          end
          vim.cmd.close()
        end
        assert(calls==0)
        for _,name in ipairs({"lazy","conform","mason-registry","config.tooling","scoper","dap","neo-tree.sources.manager"}) do
          assert(not package.loaded[name],name)
        end
      ]],
      })
      :wait(5000)
    assert.equals(0, child.signal, child.stderr)
    assert.equals(0, child.code, child.stderr)
  end)

  it("reads the current project and both pause flags without changing eligibility", function()
    settings.configure({ editing = { format_on_save = false } })
    has(report(), "On save: off")
    settings.for_project(vim.fn.getcwd(-1, -1), { editing = { format_on_save = true } })
    has(report(), "On save: enabled")
    vim.g.disable_autoformat, vim.b.disable_autoformat = true, true
    has(report(), "Pauses: global on, buffer on")
    vim.g.disable_autoformat = nil
    has(report(), "paused (buffer)")
    vim.b.disable_autoformat = nil
    for _, case in ipairs({
      { "readonly", true, "read-only" },
      { "binary", true, "binary" },
      { "modifiable", false, "not modifiable" },
      { "filetype", "diff", "diff filetype" },
      { "buftype", "nofile", "special buffer" },
    }) do
      local old = vim.bo[case[1]]
      vim.bo[case[1]] = case[2]
      has(report(), "skipped (" .. case[3] .. ")")
      vim.bo[case[1]] = old
    end
    vim.b.big_file = true
    vim.b.big_file_recovery = "on_edit"
    has(report(), "skipped (large file)")
    has(report("WorkspaceInfo"), "large file (on_edit)")
    vim.b.big_file = nil
    api.nvim_buf_set_name(buf, "fixture://virtual/buffer")
    has(report(), "skipped (virtual file)")
  end)

  it("defers dynamic save, formatter, filter, trim and root decisions", function()
    local conform = require("conform")
    local calls = 0
    local function trap()
      calls = calls + 1
      error("SYNTHETIC_PRIVATE")
    end
    settings.configure({
      editing = { trim_whitespace = trap },
      project = { root = trap },
      debug = { root = trap, launch_file = trap },
    })
    local opts = require("config.plugin_spec").options("conform.nvim")
    local before, after = opts.format_on_save, opts.format_after_save
    local old, formats = conform.formatters_by_ft.lua, conform.formatters.stylua
    local ok, err = pcall(function()
      opts.format_on_save = trap
      has(report(), "custom Conform format_on_save")
      opts.format_on_save, opts.format_after_save = nil, trap
      has(report(), "custom Conform format_after_save")
      for _, entry in ipairs({ trap, { "stylua", filter = trap } }) do
        conform.formatters_by_ft.lua = entry
        has(report(), "undetermined")
      end
      conform.formatters_by_ft.lua = old
      for _, override in ipairs({ trap, { command = trap }, { condition = trap }, { cwd = trap } }) do
        conform.formatters.stylua = override
        has(report(), "undetermined")
        local workspace = report("WorkspaceInfo")
        has(workspace, "computed at launch")
        assert.is_nil(workspace:find("SYNTHETIC_PRIVATE"))
      end
    end)
    conform.formatters_by_ft.lua, conform.formatters.stylua = old, formats
    opts.format_on_save, opts.format_after_save = before, after
    assert(ok, err)
    assert.equals(0, calls)
  end)

  it("follows the original split on refresh and stops after replacement or closure", function()
    vim.cmd.vsplit()
    local other = api.nvim_get_current_win()
    vim.cmd.enew()
    ft("cpp")
    api.nvim_set_current_win(win)
    vim.cmd.FormatInfo()
    local refresh = vim.fn.maparg("r", "n", false, true).callback
    api.nvim_buf_set_lines(buf, 0, -1, false, { "new draft" })
    vim.b[buf].disable_autoformat = true
    api.nvim_set_current_win(other)
    refresh()
    has(contents(), "Filetype: lua")
    has(contents(), "Pauses: global off, buffer on")
    api.nvim_win_set_buf(win, api.nvim_win_get_buf(other))
    vim.fn.maparg("r", "n", false, true).callback()
    has(contents(), "changed buffers")
    vim.fn.maparg("q", "n", false, true).callback()
    api.nvim_win_set_buf(win, buf)
    api.nvim_set_current_win(win)
    vim.cmd.WorkspaceInfo()
    api.nvim_win_close(win, true)
    vim.fn.maparg("r", "n", false, true).callback()
    has(contents(), "Original window was closed")
    vim.fn.maparg("q", "n", false, true).callback()
    assert.same({ "new draft" }, api.nvim_buf_get_lines(buf, 0, -1, false))
  end)

  it("refreshes build state and formatting from the invoking tab", function()
    local previous = package.loaded.scoper
    local status = {
      mode = "filtered",
      startup = { state = "waiting" },
      freshness = "pending",
      selection = { path = dir .. "/build/compile_commands.json" },
    }
    package.loaded.scoper = {
      status_snapshot = function()
        assert.equals(win, api.nvim_get_current_win())
        return { root = dir, scope = "demo", lsp = status }
      end,
    }
    local ok, err = pcall(function()
      ft("cpp")
      vim.cmd.WorkspaceInfo()
      has(contents(), "clangd mode: filtered")
      has(contents(), "clangd startup: waiting")
      has(contents(), "/build/compile_commands.json")
      local refresh = vim.fn.maparg("r", "n", false, true).callback
      vim.cmd.tabnew()
      ft("python")
      status.freshness = "stale"
      status.startup.state = "ready"
      api.nvim_buf_set_lines(buf, 0, -1, false, { "unsaved" })
      refresh()
      local result = contents()
      has(result, "Filetype: cpp")
      has(result, "unsaved edits")
      has(result, "clangd startup: ready")
      has(result, ":ScoperLspReload")
      has(result, "Formatting")
      assert.is_nil(result:find("ruff_format", 1, true))
      vim.cmd.close()
      vim.cmd("tabclose!")
      assert.equals("unsaved", api.nvim_buf_get_lines(buf, 0, 1, false)[1])
    end)
    package.loaded.scoper = previous
    assert(ok, err)
  end)

  -- Real Neovim LSP clients with a deterministic in-process transport.
  local function attach(name, requests)
    local function server(dispatch)
      local id, stopped = 0, false
      return {
        request = function(method, _, callback)
          id = id + 1
          if method == "textDocument/formatting" then requests[#requests + 1] = name end
          vim.schedule(function()
            callback(nil, method == "initialize" and {
              capabilities = {
                documentFormattingProvider = true,
                hoverProvider = true,
              },
            } or {})
          end)
          return true, id
        end,
        notify = function()
          return true
        end,
        is_closing = function()
          return stopped
        end,
        terminate = function()
          stopped = true
          dispatch.on_exit(0, 0)
        end,
      }
    end
    ids[#ids + 1] =
      assert(vim.lsp.start({ name = name, cmd = server, root_dir = dir }, { bufnr = buf }))
  end

  it("matches two attached clients and only formats when actually asked", function()
    local conform = require("conform")
    local requests = {}
    attach("fixture-one", requests)
    attach("fixture-two", requests)
    assert(vim.wait(3000, function()
      return #require("config.lsp_format").clients(buf) == 2
    end))
    vim.env.PATH = dir
    local info = report()
    has(info, "Plan: LSP")
    has(info, "fixture-one")
    has(info, "fixture-two")
    local ws = report("WorkspaceInfo")
    has(ws, "formatting, hover")
    has(ws, "LSP fallback")
    assert.same({}, requests)
    conform.format({ bufnr = buf, async = false })
    assert.equals(2, #requests)
    require("config.lsp_format").format(buf)
    assert(vim.wait(3000, function()
      return #requests == 4
    end))
    assert.equals(requests[1], requests[3])
    assert.equals(requests[2], requests[4])
    assert.are_not.equal(requests[1], requests[2])
  end)

  it("shows EditorConfig and distinguishes independent trimming from Conform", function()
    vim.fn.writefile({ "[*]", "trim_trailing_whitespace = false" }, dir .. "/.editorconfig")
    require("editorconfig").config(buf)
    ft("text")
    local info = report()
    has(info, ".editorconfig")
    has(info, "EditorConfig owns trim_trailing_whitespace")
    has(info, "LSP policy: prefer")
    has(info, "trim_whitespace — built-in")
    assert.equals("draft  ", api.nvim_get_current_line())
    vim.cmd("silent write")
    assert.same({ "draft  " }, vim.fn.readfile(dir .. "/src/draft"))
    require("conform").format({ bufnr = buf })
    assert.equals("draft", api.nvim_get_current_line())
  end)

  it("keeps the declared order visible when a custom command needs a callback", function()
    local conform = require("conform")
    local old, saved = conform.formatters_by_ft.lua, conform.formatters.project_tool
    local calls = 0
    conform.formatters_by_ft.lua = { "project_tool", "stylua", stop_after_first = true }
    conform.formatters.project_tool = function()
      calls = calls + 1
      return { command = "project-format" }
    end
    local ok, err = pcall(function()
      local info = report()
      has(info, "1. project_tool")
      has(info, "2. stylua")
      has(info, "undetermined")
      assert.equals(0, calls)
    end)
    conform.formatters_by_ft.lua, conform.formatters.project_tool = old, saved
    assert(ok, err)
  end)

  it("shows Conform's unlisted-filetype fallback for an empty override", function()
    local conform = require("conform")
    local saved = conform.formatters_by_ft.c
    ft("c")
    conform.formatters_by_ft.c = {}
    local ok, err = pcall(function()
      local result = report()
      has(result, "Plan: trim_whitespace")
      has(result, "LSP policy: prefer")
      assert.equals("draft  ", api.nvim_get_current_line())
      conform.format({ bufnr = buf })
      assert.equals("draft", api.nvim_get_current_line())
    end)
    conform.formatters_by_ft.c = saved
    assert(ok, err)
  end)

  if vim.fn.has("win32") == 1 then return end
  it("matches actual Conform child processes, fallback and first-available ordering", function()
    local conform = require("conform")
    local bin = dir .. "/bin"
    vim.fn.mkdir(bin, "p")
    vim.env.FORMAT_TEST_LOG = dir .. "/calls"
    vim.env.PATH = bin
    local function executable(name)
      local file = bin .. "/" .. name
      vim.fn.writefile({
        "#!/bin/sh",
        -- Tombi discovers nested projects from cwd. A cold schema fetch
        -- can exceed the save timeout even when stdin formatting is fast.
        [[if [ "${0##*/}" = tombi ]; then]],
        [[  [ "${PWD##*/}" = src ] && [ "$TOMBI_OFFLINE" = true ] || exit 1]],
        [[fi]],
        [[echo "${0##*/}" >> "$FORMAT_TEST_LOG"]],
        "/bin/cat",
      }, file)
      assert.equals(1, vim.fn.setfperm(file, "rwx------"))
    end
    local function run(kind, expected, commands, config)
      ft(kind)
      vim.fn.delete(vim.env.FORMAT_TEST_LOG)
      if config then vim.fn.writefile({}, dir .. "/" .. config) end
      local info = report()
      has(info, "Plan: " .. expected)
      if config then has(info, config) end
      if kind == "javascript" then has(info, "stop_after_first: true") end
      assert.is_nil(vim.uv.fs_stat(vim.env.FORMAT_TEST_LOG))
      conform.format({ bufnr = buf, async = false })
      assert.same(commands, vim.fn.readfile(vim.env.FORMAT_TEST_LOG))
    end
    has(report(), "stylua unavailable")
    has(report(), "nothing available")
    ft("toml")
    has(report(), "tombi unavailable")
    for _, name in ipairs({ "stylua", "clang-format", "ruff", "prettier", "tombi" }) do
      executable(name)
    end
    run("lua", "stylua", { "stylua" }, ".stylua.toml")
    run("cpp", "clang_format", { "clang-format" }, ".clang-format")
    run("toml", "tombi", { "tombi" }, ".tombi.toml")
    run("python", "ruff_format → ruff_organize_imports", { "ruff", "ruff" }, "pyproject.toml")
    ft("javascript")
    has(report(), "Node missing")
    executable("node")
    run("javascript", "prettier", { "prettier" }, ".prettierrc")
    executable("prettierd")
    run("markdown", "prettierd", { "prettierd" })
    -- Conform can resolve a different executable than the one on PATH.
    local local_bin = dir .. "/node_modules/.bin"
    vim.fn.mkdir(local_bin, "p")
    assert(vim.uv.fs_copyfile(bin .. "/prettierd", local_bin .. "/prettierd"))
    vim.fn.setfperm(local_bin .. "/prettierd", "rwx------")
    has(report(), "node_modules/.bin/prettierd available")
    run("javascript", "prettierd", { "prettierd" })
    settings.configure({ editing = { format_on_save = true } })
    vim.fn.delete(vim.env.FORMAT_TEST_LOG)
    has(report(), "On save: enabled")
    vim.cmd("silent write")
    assert.same({ "prettierd" }, vim.fn.readfile(vim.env.FORMAT_TEST_LOG))
  end)
end)
