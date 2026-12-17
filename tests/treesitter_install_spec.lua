local drain = dofile("tests/fixtures/drain.lua")
describe("on-demand parser installation", function()
  local original_ts, original_add, original_executable, original_notify, original_auto_install
  local attempts, notes, installed, result, task_error, fake_time, original_time
  local buf, second, previous_cc
  local on_install

  before_each(function()
    second, on_install = nil, nil
    original_auto_install, vim.g.treesitter_auto_install = vim.g.treesitter_auto_install, true
    original_ts = package.loaded["nvim-treesitter"]
    original_add = vim.treesitter.language.add
    original_executable = vim.fn.executable
    original_notify = vim.notify
    original_time = os.time
    attempts, notes, installed, result, task_error, fake_time = 0, {}, false, false, nil, 1000
    os.time = function()
      return fake_time
    end
    vim.notify = function(msg)
      notes[#notes + 1] = msg
    end
    previous_cc, vim.env.CC = vim.env.CC, "fixture-cc"
    local available = { ["fixture-cc"] = true, ["tree-sitter"] = true, curl = true, tar = true }
    vim.fn.executable = function(name)
      return available[name] and 1 or original_executable(name)
    end
    vim.treesitter.language.add = function(lang, opts)
      if lang == "audit_parser" then return installed end
      return original_add(lang, opts)
    end
    local startup = false
    package.loaded["nvim-treesitter"] = {
      setup = function() end,
      get_available = function()
        return { "audit_parser" }
      end,
      install = function(languages)
        -- The config callback below also schedules its startup-list install;
        -- count only this test's synthetic on-demand parser.
        if vim.tbl_contains(languages, "audit_parser") then
          attempts = attempts + 1
          if on_install then return on_install() end
        else
          startup = true
        end
        return {
          await = function(_, callback)
            callback(task_error, result)
          end,
        }
      end,
    }
    local spec = dofile(vim.fn.getcwd() .. "/lua/plugins/treesitter.lua")[1]
    spec.config(nil, { parsers = { "lua" } })
    -- Startup uses a timer. Its completion is then scheduled separately.
    assert.is_true(vim.wait(1000, function()
      return startup
    end, 1))
    drain()
    buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_call(buf, function()
      vim.cmd("noautocmd setlocal filetype=audit_parser")
    end)
  end)

  after_each(function()
    vim.g.treesitter_auto_install = original_auto_install
    if second then vim.api.nvim_buf_delete(second, { force = true }) end
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    package.loaded["nvim-treesitter"] = original_ts
    vim.treesitter.language.add = original_add
    vim.fn.executable, vim.env.CC = original_executable, previous_cc
    vim.notify = original_notify
    os.time = original_time
  end)

  local function filetype()
    vim.api.nvim_exec_autocmds("FileType", { buf = buf, group = "user_treesitter" })
    drain()
  end

  local function hold_requests()
    local callbacks = {}
    on_install = function()
      return {
        await = function(_, callback)
          callbacks[#callbacks + 1] = callback
        end,
      }
    end
    return callbacks
  end

  it("requests a missing parser once across restored buffers that missed FileType", function()
    second = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_call(second, function()
      vim.cmd("noautocmd setlocal filetype=audit_parser")
    end)
    hold_requests()
    vim.api.nvim_exec_autocmds("SessionLoadPost", { group = "user_treesitter_session" })
    assert.is_true(vim.wait(1000, function()
      return attempts > 0
    end, 1))
    local restored = attempts
    filetype()
    assert.equals(1, attempts)
    assert.equals(1, restored)
  end)

  for _, stage in ipairs({ "install", "await" }) do
    it("retries after a synchronous " .. stage .. " exception", function()
      on_install = function()
        local function fail()
          error(stage .. " exception")
        end
        if stage == "install" then fail() end
        return { await = fail }
      end
      filetype()
      fake_time = fake_time + 299
      filetype()
      assert.equals(1, attempts)
      on_install = nil
      fake_time = fake_time + 2
      filetype()
      assert.equals(2, attempts)
      assert.is_truthy(table.concat(notes, "\n"):find(stage .. " exception", 1, true))
    end)
  end

  it("releases startup ownership when the batch throws with a buffer waiting", function()
    on_install = function()
      error("startup exception")
    end
    dofile(vim.fn.getcwd() .. "/lua/plugins/treesitter.lua")[1].config(
      nil,
      { parsers = { "audit_parser" } }
    )
    -- Settle the startup batch after a buffer has requested its parser.
    vim.api.nvim_exec_autocmds("FileType", { buf = buf, group = "user_treesitter" })
    assert.is_true(vim.wait(1000, function()
      return table.concat(notes, "\n"):find("startup exception", 1, true) ~= nil
    end, 1))
    assert.equals(1, attempts)
    assert.is_truthy(table.concat(notes, "\n"):find("startup exception", 1, true))
    on_install = nil
    filetype()
    assert.equals(1, attempts)
    fake_time = fake_time + 301
    filetype()
    assert.equals(2, attempts)
  end)

  it("settles a repeated failure callback once", function()
    local callbacks = hold_requests()
    filetype()
    notes = {}
    callbacks[1]("first failure", false)
    callbacks[1]("duplicate failure", false)
    drain()
    assert.equals(1, #notes)
    assert.is_truthy(notes[1]:find("first failure", 1, true))
  end)

  it("ignores an old completion while the new setup owns a pending install", function()
    local callbacks = hold_requests()
    filetype()
    dofile(vim.fn.getcwd() .. "/lua/plugins/treesitter.lua")[1].config(nil, { parsers = { "lua" } })
    filetype()
    assert.equals(2, attempts)
    notes = {}
    callbacks[1]("stale failure", false)
    filetype()
    assert.same({}, notes)
    assert.equals(2, attempts)
    callbacks[2]("current failure", false)
    drain()
    assert.equals(1, #notes)
    assert.is_truthy(notes[1]:find("current failure", 1, true))
  end)

  it("backs off when the installer returns false without throwing", function()
    filetype()
    assert.are.equal(1, attempts)
    filetype()
    assert.are.equal(1, attempts)
    assert.is_truthy(table.concat(notes, "\n"):find("install failed", 1, true))

    fake_time = fake_time + 300
    filetype()
    assert.are.equal(2, attempts)
  end)

  it("defers first-use installation until an ordinary buffer needs the parser", function()
    vim.b[buf].big_file = true
    filetype()
    assert.equals(0, attempts)
    vim.b[buf].big_file = nil
    filetype()
    assert.equals(1, attempts)
  end)

  it("honors the opt-out for both startup and first-use installation", function()
    vim.g.treesitter_auto_install = false
    dofile(vim.fn.getcwd() .. "/lua/plugins/treesitter.lua")[1].config(nil, {
      parsers = { "audit_parser" },
    })
    filetype()
    assert.equals(0, attempts)
  end)

  it("does not provision on first use when the selected parser list is empty", function()
    dofile(vim.fn.getcwd() .. "/lua/plugins/treesitter.lua")[1].config(nil, { parsers = {} })
    filetype()
    assert.equals(0, attempts)
  end)

  it("skips both startup and first-use builds without a compiler", function()
    local tooling = require("config.tooling")
    local msvc = tooling.msvc_install_path
    tooling.msvc_install_path = function()
      return nil
    end
    vim.fn.executable = function(name)
      return (name == "tree-sitter" or name == "curl" or name == "tar") and 1 or 0
    end
    local ok, err = pcall(function()
      dofile(vim.fn.getcwd() .. "/lua/plugins/treesitter.lua")[1].config(
        nil,
        { parsers = { "audit_parser" } }
      )
      filetype()
      assert.equals(0, attempts)
      assert.same({}, notes)
    end)
    tooling.msvc_install_path = msvc
    assert.is_true(ok, tostring(err))
  end)

  it("also backs off when the async task raises an error", function()
    task_error = "test download failure"
    filetype()
    filetype()
    assert.are.equal(1, attempts)
    assert.is_truthy(table.concat(notes, "\n"):find(task_error, 1, true))
  end)
end)
