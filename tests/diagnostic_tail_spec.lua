local diagnostics = require("config.diagnostics")

describe("diagnostic dump log I/O", function()
  local dir, log_path, log_name, notify, stdpath, messages
  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    log_path = dir .. "/lsp.log"
    log_name, notify, stdpath = vim.lsp.log.get_filename, vim.notify, vim.fn.stdpath
    vim.lsp.log.get_filename = function()
      return log_path
    end
    messages = {}
    vim.notify = function(message, level)
      messages[#messages + 1] = { message, level }
    end
    vim.fn.stdpath = function(kind)
      if kind == "log" then return dir .. "/dumps" end
      return stdpath(kind)
    end
  end)
  after_each(function()
    vim.lsp.log.get_filename, vim.notify, vim.fn.stdpath = log_name, notify, stdpath
    vim.fn.delete(dir, "rf")
  end)

  it("reports the effective read threshold in bytes even with a malformed override", function()
    local saved = vim.g.big_file_size
    for _, value in ipairs({ "invalid", "12345" }) do
      vim.g.big_file_size = value
      local ok, path = pcall(diagnostics.dump)
      vim.g.big_file_size = saved
      assert.is_true(ok, tostring(path))
      local text = table.concat(vim.fn.readfile(path), "\n")
      local expected = value == "invalid" and "1048576" or value
      assert.matches("g:big_file_size = " .. expected .. " bytes", text)
    end
  end)

  it("trims old messages without losing the latest notice or the log tail", function()
    local exec = vim.api.nvim_exec2
    vim.fn.writefile({ "log still present" }, log_path)
    vim.api.nvim_exec2 = function(cmd, opts)
      if cmd == "messages" then
        return { output = "old notice" .. string.rep("a", 200 * 1024) .. "new notice" }
      end
      return exec(cmd, opts)
    end
    local ok, path = pcall(diagnostics.dump)
    vim.api.nvim_exec2 = exec
    assert.is_true(ok, tostring(path))
    local text = table.concat(vim.fn.readfile(path), "\n")
    local history = assert(text:match("===== :messages =====\n\n(.-)\n\n===== Active LSP clients"))
    assert.equals(128 * 1024, #history)
    assert.is_true(vim.startswith(history, "<truncated>"))
    assert.is_true(vim.endswith(history, "new notice"))
    assert.is_truthy(text:find("log still present", 1, true))
  end)

  it("keeps whole UTF-8 characters at both section boundaries and in long log lines", function()
    local exec, dap = vim.api.nvim_exec2, package.loaded.dap
    local long = string.rep("界", 50001)
    vim.fn.writefile({ long }, log_path, "b")
    vim.api.nvim_exec2 = function(cmd, opts)
      if cmd == "messages" then return { output = long } end
      return exec(cmd, opts)
    end
    package.loaded.dap = {
      session = function()
        return { adapter = { type = "executable" }, config = { program = string.rep("界", 43687) } }
      end,
    }
    local ok, path = pcall(diagnostics.dump)
    vim.api.nvim_exec2, package.loaded.dap = exec, dap
    assert.is_true(ok, tostring(path))
    local text = table.concat(vim.fn.readfile(path), "\n")
    local history = assert(text:match("===== :messages =====\n\n(.-)\n\n===== Active LSP clients"))
    local debugger = assert(text:match("===== DAP session =====\n\n(.-)\n\n===== Plugins"))
    assert.is_true(vim.startswith(history, "<truncated>\n界"))
    assert.is_true(vim.endswith(debugger, "界\n<truncated>"))
    assert.is_true(#history <= 128 * 1024 and #debugger <= 128 * 1024)
    assert.is_truthy(text:find("showing last 64 KiB of 146 KiB)\n\n界", 1, true))
  end)

  it("retains a bounded tail when a log line exceeds the tail limit", function()
    vim.fn.writefile({ string.rep("A", 128 * 1024) }, log_path, "b")
    local dump = diagnostics.dump()
    local contents = table.concat(vim.fn.readfile(dump), "\n")
    local body = contents:match("showing last 64 KiB of 128 KiB%)\n\n(A+)")
    assert.is_not_nil(body)
    assert.are.equal(64 * 1024, #body)
  end)

  local posix_it = vim.fn.has("win32") == 0 and it or pending
  posix_it("keeps reports private on POSIX systems", function()
    local dest = diagnostics.dump()
    assert.equals(0, bit.band(vim.uv.fs_stat(dest).mode, 63))
  end)

  local fifo_it = vim.fn.executable("mkfifo") == 1 and posix_it or pending
  fifo_it("skips a POSIX FIFO log without blocking", function()
    vim.fn.system({ "mkfifo", log_path })
    assert.are.equal(0, vim.v.shell_error)
    local script = dir .. "/fifo.lua"
    vim.fn.writefile({
      "vim.opt.rtp:prepend(" .. vim.inspect(vim.fn.getcwd()) .. ")",
      "vim.lsp.log.get_filename = function() return " .. vim.inspect(log_path) .. " end",
      "io.stdout:write(assert(require('config.diagnostics').dump()))",
    }, script)
    -- wait(timeout) sends SIGKILL on expiration, so a regression fails
    -- without leaving a child stuck in the FIFO's blocking open().
    local result = vim
      .system(
        { vim.v.progpath, "--headless", "-u", "NONE", "-l", script },
        { text = true, env = { XDG_STATE_HOME = dir } }
      )
      :wait(1000)
    assert.are.equal(0, result.signal, result.stderr)
    assert.are.equal(0, result.code, result.stderr)
    local report = vim.fn.readfile(result.stdout)
    assert.is_true(vim.tbl_contains(report, "(not a regular file: " .. log_path .. ")"))
  end)

  it("reports an actual directory-creation failure instead of throwing", function()
    vim.fn.writefile({ "blocking file" }, dir .. "/dumps")
    local ok, result = pcall(diagnostics.dump)
    assert.is_true(ok)
    assert.is_nil(result)
    assert.are.equal(vim.log.levels.ERROR, messages[#messages][2])
    assert.is_truthy(messages[#messages][1]:find("FAILED", 1, true))
  end)

  it("reports a failed descriptor write instead of announcing success", function()
    local write = vim.uv.fs_write
    vim.uv.fs_write = function()
      return nil, "injected disk failure"
    end
    local ok, result = pcall(diagnostics.dump)
    vim.uv.fs_write = write
    assert.is_true(ok)
    assert.is_nil(result)
    assert.are.equal(vim.log.levels.ERROR, messages[#messages][2])
    assert.is_truthy(messages[#messages][1]:find("FAILED", 1, true))
  end)

  it("does not activate the debugger merely to report that it is unused", function()
    local loaded, preload = package.loaded.dap, package.preload.dap
    local attempts = 0
    package.loaded.dap = nil
    package.preload.dap = function()
      attempts = attempts + 1
      return {
        session = function()
          return nil
        end,
      }
    end
    local ok, dump = pcall(diagnostics.dump)
    package.loaded.dap, package.preload.dap = loaded, preload
    assert.is_true(ok, tostring(dump))
    assert.equals(0, attempts)
    assert.is_truthy(table.concat(vim.fn.readfile(dump), "\n"):find("no active session", 1, true))
  end)

  it("records debugger inspection failures while retaining the rest of the report", function()
    local loaded, lazy = package.loaded.dap, package.loaded.lazy
    package.loaded.dap = {
      session = function()
        error("adapter session unavailable")
      end,
    }
    package.loaded.lazy = {
      plugins = function()
        error("plugin inventory unavailable")
      end,
    }
    local ok, dump = pcall(diagnostics.dump)
    package.loaded.dap, package.loaded.lazy = loaded, lazy
    assert.is_true(ok, tostring(dump))
    local text = table.concat(vim.fn.readfile(dump), "\n")
    assert.matches("debugger inspection failed", text)
    assert.is_nil((text:find("adapter session unavailable", 1, true)))
    assert.is_truthy(text:find("plugin inventory unavailable", 1, true))
    assert.is_truthy(text:find("===== LSP log tail", 1, true))
  end)

  it("uses copied public Scoper status without reading private integration fields", function()
    local scoper, integration = package.loaded.scoper, package.loaded["scoper.lsp"]
    package.loaded.scoper = {
      status_snapshot = function()
        return {
          root = "/public/project",
          lsp = { mode = "selected", selection = { path = "/external/compile_commands.json" } },
          scope = "headers",
          enabled = true,
          definition = { include = { "include" }, exclude = {} },
        }
      end,
    }
    package.loaded["scoper.lsp"] = setmetatable({}, {
      __index = function(_, name)
        error("Private field accessed: " .. name)
      end,
    })
    local ok, result = pcall(function()
      local dump = diagnostics.dump()
      local contents = table.concat(vim.fn.readfile(dump), "\n")
      assert.is_truthy(contents:find("/public/project", 1, true))
      assert.is_truthy(contents:find("/external/compile_commands.json", 1, true))
      assert.is_truthy(contents:find('mode = "selected"', 1, true))
      assert.is_nil(contents:find("Private field accessed", 1, true))
    end)
    package.loaded.scoper, package.loaded["scoper.lsp"] = scoper, integration
    assert.is_true(ok, tostring(result))
  end)
end)
