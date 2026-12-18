local api = vim.api
local diagnostics = require("config.diagnostics")

local function read(path)
  return table.concat(vim.fn.readfile(path, "b"), "\n")
end

describe("local diagnostic summaries", function()
  local dir, original, buf, notifications
  local marker = "PRIVATE_CANARY_漢λ"
  local secret = marker .. " token/secret?api_key=1234"
  local ns = api.nvim_create_namespace("test.diagnostic.share")
  local function command(cmd)
    vim.cmd(cmd)
    local names = {}
    for name in vim.fs.dir(dir) do
      if name:match("^diagnostic.*%.txt$") then names[#names + 1] = name end
    end
    assert.equals(1, #names)
    local path = vim.fs.joinpath(dir, names[1])
    local text = read(path)
    vim.fn.delete(path)
    return text, names[1]
  end

  before_each(function()
    dir = vim.fn.tempname() .. "/" .. marker .. " [repo] %$"
    vim.fn.mkdir(dir, "p")
    original = {
      notify = vim.notify,
      stdpath = vim.fn.stdpath,
      log = vim.lsp.log.get_filename,
      clients = vim.lsp.get_clients,
      count = vim.diagnostic.count,
      dap = package.loaded.dap,
      scoper = package.loaded.scoper,
      lazy = package.loaded.lazy,
      open = vim.uv.fs_open,
      write = vim.uv.fs_write,
      exec = api.nvim_exec2,
      buffers = api.nvim_list_bufs,
      system = vim.system,
      env = vim.env.DIAGNOSTIC_TEST_KEY,
    }
    notifications = {}
    vim.notify = function(text, level)
      notifications[#notifications + 1] = { text, level }
    end
    vim.fn.stdpath = function(kind)
      if kind == "log" then return dir end
      return original.stdpath(kind)
    end
    vim.lsp.log.get_filename = function()
      return dir .. "/lsp.log"
    end
    buf = api.nvim_create_buf(true, false)
  end)

  after_each(function()
    vim.uv.fs_open, vim.uv.fs_write = original.open, original.write
    vim.lsp.get_clients, vim.diagnostic.count = original.clients, original.count
    vim.notify, vim.fn.stdpath, vim.lsp.log.get_filename =
      original.notify, original.stdpath, original.log
    package.loaded.dap, package.loaded.scoper, package.loaded.lazy =
      original.dap, original.scoper, original.lazy
    api.nvim_exec2, api.nvim_list_bufs, vim.system =
      original.exec, original.buffers, original.system
    vim.env.DIAGNOSTIC_TEST_KEY = original.env
    vim.diagnostic.reset(ns)
    api.nvim_buf_delete(buf, { force = true })
    vim.fn.delete(dir, "rf")
  end)

  it("keeps the full and raw workflows separate from the serialized sharing command", function()
    local shared = { args = { "--password", secret }, env = { USER = marker .. "_ENV" } }
    shared.environment = { { name = "TOKEN", value = marker .. "_ROW" } }
    shared.loop = shared
    package.loaded.dap = {
      session = function()
        return { adapter = shared, config = shared }
      end,
    }
    package.loaded.scoper = {
      status_snapshot = function()
        return { root = dir, scope = marker, enabled = true, lsp = { cmd = shared.args } }
      end,
    }
    package.loaded.lazy = {
      plugins = function()
        return {
          { name = marker .. "_PLUGIN", url = "https://user:" .. secret .. "@example.invalid" },
        }
      end,
    }
    vim.env.DIAGNOSTIC_TEST_KEY = secret
    api.nvim_buf_set_name(buf, dir .. "/" .. marker .. "_FILE.lua")
    api.nvim_buf_set_lines(buf, 0, -1, false, { marker .. "_SOURCE" })
    vim.bo[buf].filetype = "lua"
    vim.diagnostic.set(ns, buf, {
      { lnum = 0, col = 0, message = marker .. "_ERROR", source = secret, severity = 1 },
    })
    vim.lsp.get_clients = function()
      return {
        {
          id = 1,
          name = "clangd",
          root_dir = dir,
          config = shared,
          attached_buffers = { [buf] = true },
        },
        { id = 2, name = "private_server_812", config = { cmd = shared.args } },
        { id = 3, name = "tombi", config = {} },
      }
    end
    api.nvim_echo({ { marker .. "_MESSAGE" } }, true, {})
    for _, suffix in ipairs({ "", ".old" }) do
      vim.fn.writefile(
        { string.rep("x", 256 * 1024) .. marker .. "_LOG" .. suffix },
        dir .. "/lsp.log" .. suffix
      )
    end
    for _, cmd in ipairs({ "DiagnosticDump", "DiagnosticDump!" }) do
      local text = command(cmd)
      for _, suffix in ipairs({ "_MESSAGE", "_LOG", "_LOG.old", "_FILE", "_PLUGIN" }) do
        assert.is_truthy(text:find(marker .. suffix, 1, true), suffix)
      end
      assert.is_truthy(text:find("--password", 1, true))
      for _, suffix in ipairs({ "_ENV", "_ROW" }) do
        assert.equals(cmd == "DiagnosticDump!", text:find(marker .. suffix, 1, true) ~= nil)
      end
    end

    local text, name = command("DiagnosticShare")
    assert.matches("^diagnostic%-share_", name)
    assert.is_nil(text:find(marker, 1, true))
    for _, private in ipairs({
      "private_server_812",
      "password",
      "example.invalid",
      vim.env.HOME,
      vim.fn.getcwd(),
    }) do
      assert.is_nil(text:find(private, 1, true))
    end
    assert.matches("REVIEW BEFORE SHARING", text)
    assert.matches("Neovim: %d+%.%d+%.%d+", text)
    assert.matches("lua=1", text)
    assert.matches("clangd=1", text)
    assert.matches("tombi=1", text)
    assert.matches("other=1", text)
    assert.matches("errors=1", text)
    assert.matches("git=yes", text)
    assert.matches("lazy.nvim", text, 1, true)
    assert.is_true(#text < 4096)
    assert.is_false(pcall(vim.cmd, "DiagnosticShare!"))
    assert.is_false(pcall(vim.cmd, "DiagnosticShare extra"))
  end)

  it("offers the report guide through command completion at the privacy instructions", function()
    assert.is_true(
      vim.tbl_contains(vim.fn.getcompletion("ConfigHelp diag", "cmdline"), "diagnostics")
    )
    local view = assert(require("config.guides").show("diagnostics"))
    local title = api.nvim_get_current_line()
    view.close()
    assert.equals("## Share diagnostics", title)
  end)

  it("ignores private filetypes, cyclic metadata and callback-backed fields", function()
    vim.bo[buf].filetype = "internal_sentinel_917"
    local calls = 0
    local function forbidden()
      calls = calls + 1
      error(secret)
    end
    local private = setmetatable({
      name = string.rep(marker, 128 * 1024),
      session = forbidden,
      plugins = forbidden,
      status_snapshot = forbidden,
      opts = forbidden,
      args = { secret },
      env = { TOKEN = secret },
    }, { __index = forbidden, __tostring = forbidden, __pairs = forbidden })
    private.config, private.adapter = private, private
    package.loaded.dap, package.loaded.scoper, package.loaded.lazy = private, private, private
    local clients = {}
    for i = 1, 8192 do
      clients[i] = private
    end
    clients[1] = setmetatable({}, { __index = forbidden })
    vim.lsp.get_clients = function()
      return clients
    end
    api.nvim_exec2, vim.lsp.log.get_filename, vim.system = forbidden, forbidden, forbidden
    local text = read(assert(diagnostics.share()))
    assert.equals(0, calls)
    assert.is_nil(text:find(marker, 1, true))
    assert.is_nil(text:find("internal_sentinel_917", 1, true))
    assert.matches("other=256 %(first 256 only%)", text)
    assert.matches("nvim%-dap", text)
    assert.is_true(#text < 4096)
  end)

  it("marks a bounded buffer sample without trying to visit the rest", function()
    local ids = {}
    for i = 1, 4096 do
      ids[i] = buf
    end
    ids[4097] = -1
    api.nvim_list_bufs = function()
      return ids
    end
    local text = read(assert(diagnostics.share()))
    assert.matches("total=4097, sampled=4096, loaded=4096", text)
  end)

  it("reports unavailable sections without serializing provider errors or falling back", function()
    vim.lsp.get_clients = function()
      error(secret)
    end
    vim.diagnostic.count = function()
      return { [1] = secret }
    end
    local text = read(assert(diagnostics.share()))
    assert.is_nil(text:find(marker, 1, true))
    assert.matches("Active LSP clients: unavailable", text)
    assert.matches("Diagnostics: unavailable", text)
    assert.matches("Executables found: git=yes", text)
    assert.matches("review before sharing", notifications[#notifications][1])
  end)

  it("reports blocked directories and denied creates without a fallback location", function()
    local blocked = dir .. "/not-a-directory"
    vim.fn.writefile({ marker }, blocked)
    vim.fn.stdpath = function()
      return blocked .. "/missing"
    end
    assert.is_nil(diagnostics.share())
    assert.equals(vim.log.levels.ERROR, notifications[#notifications][2])
    assert.same({ marker }, vim.fn.readfile(blocked))
    vim.fn.stdpath = function()
      return dir
    end
    vim.uv.fs_open = function()
      return nil, "permission denied", "EACCES"
    end
    assert.is_nil(diagnostics.share())
    assert.equals(vim.log.levels.ERROR, notifications[#notifications][2])
    assert.matches("permission denied", notifications[#notifications][1])
  end)

  it("never announces success on a short write", function()
    vim.uv.fs_write = function(fd, body, offset)
      return original.write(fd, body:sub(1, 10), offset)
    end
    assert.is_nil(diagnostics.share())
    assert.equals(vim.log.levels.ERROR, notifications[#notifications][2])
    assert.matches("short write", notifications[#notifications][1])
  end)

  it("claims separate private files in competing editors without loading integrations", function()
    -- Freeze only the filename timestamp. The filesystem and all three
    -- Neovim processes are real, even if scheduling crosses a second.
    local script = dir .. "/collect.lua"
    local prefix = dir .. "/diagnostic-share_20261201_120000"
    vim.fn.writefile({ marker }, prefix .. ".txt")
    vim.fn.writefile(
      vim.split(
        [[
      vim.opt.rtp:prepend(vim.fn.getcwd())
      local dir = vim.fs.dirname(arg[0])
      local date, stdpath = os.date, vim.fn.stdpath
      os.date = function(format)
        if format == "%Y%m%d_%H%M%S" then return "20261201_120000" end
        return date(format)
      end
      vim.fn.stdpath = function(kind)
        if kind == "log" then return dir end
        return stdpath(kind)
      end
      require("config.commands")
      local called = false
      for _, name in ipairs({ "dap", "lazy", "scoper", "telescope", "diffview" }) do
        package.preload[name] = function() called = true end
      end
      vim.cmd.DiagnosticShare()
      assert(not called, "Sharing activated an integration")
      assert(require("config.diagnostics").dump())
    ]],
        "\n"
      ),
      script
    )
    local jobs = {}
    for i = 1, 3 do
      jobs[i] = vim.system({
        vim.v.progpath,
        "--headless",
        "--noplugin",
        "-u",
        "NONE",
        "-i",
        "NONE",
        "-l",
        script,
      })
    end
    local results = {}
    for i, job in ipairs(jobs) do
      results[i] = job:wait(10000)
    end
    for _, result in ipairs(results) do
      assert.equals(0, result.signal, result.stderr)
      assert.equals(0, result.code, result.stderr)
    end
    assert.same({ marker }, vim.fn.readfile(prefix .. ".txt"))
    for i = 2, 4 do
      local path = prefix .. "-" .. i .. ".txt"
      local text = read(path)
      assert.matches("REVIEW BEFORE SHARING", text)
      assert.is_nil(text:find(marker, 1, true))
      if vim.fn.has("win32") == 0 then assert.equals(0, bit.band(vim.uv.fs_stat(path).mode, 63)) end
    end
    local dumps = 0
    for name in vim.fs.dir(dir) do
      if name:match("^diagnostic_.*%.txt$") then dumps = dumps + 1 end
    end
    assert.equals(3, dumps)
  end)
end)
