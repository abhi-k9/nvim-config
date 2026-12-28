describe("parser installation completion", function()
  local original_ts, original_add, original_start, original_query, original_ready, original_notify
  local tooling = require("config.tooling")
  local buffers, starts, installed, completion, attempts
  local original_auto_install

  before_each(function()
    original_auto_install, vim.g.treesitter_auto_install = vim.g.treesitter_auto_install, true
    original_ts = package.loaded["nvim-treesitter"]
    original_add, original_start = vim.treesitter.language.add, vim.treesitter.start
    original_query, original_ready, original_notify =
      vim.treesitter.query.get, tooling.parsers_ready, vim.notify
    buffers, starts, installed, completion, attempts = {}, {}, false, nil, 0
    vim.notify = function() end
    tooling.parsers_ready = function()
      return true
    end
    vim.treesitter.language.add = function(lang, opts)
      if lang == "javascript" then return installed end
      return original_add(lang, opts)
    end
    vim.treesitter.start = function(buf)
      starts[buf] = (starts[buf] or 0) + 1
    end
    vim.treesitter.query.get = function()
      return nil
    end
    package.loaded["nvim-treesitter"] = {
      setup = function() end,
      get_available = function()
        return { "javascript" }
      end,
      install = function(languages)
        if vim.tbl_contains(languages, "javascript") then attempts = attempts + 1 end
        return {
          await = function(_, callback)
            completion = callback
          end,
        }
      end,
    }
    local spec = dofile(vim.fn.getcwd() .. "/lua/plugins/treesitter.lua")[1]
    spec.config(nil, { parsers = { "lua" } })
    -- Complete the unrelated startup batch before capturing a first-use request.
    assert.is_true(vim.wait(1000, function()
      return completion ~= nil
    end))
    completion(nil, true)
    completion = nil
  end)

  after_each(function()
    vim.g.treesitter_auto_install = original_auto_install
    for _, buf in ipairs(buffers) do
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
    package.loaded["nvim-treesitter"] = original_ts
    vim.treesitter.language.add, vim.treesitter.start = original_add, original_start
    vim.treesitter.query.get, tooling.parsers_ready, vim.notify =
      original_query, original_ready, original_notify
  end)

  local function buffer(ft)
    local buf = vim.api.nvim_create_buf(true, false)
    buffers[#buffers + 1] = buf
    vim.api.nvim_buf_call(buf, function()
      vim.cmd("noautocmd setlocal filetype=" .. ft)
    end)
    vim.api.nvim_exec_autocmds("FileType", { buf = buf, group = "user_treesitter" })
    return buf
  end

  it("skips highlighting and indent queries when FileType has no language", function()
    local queries = 0
    vim.treesitter.query.get = function()
      queries = queries + 1
    end
    local buf = buffer("")
    assert.is_nil(starts[buf])
    assert.equals(0, queries)
  end)

  it("skips a restored highlighter only when the language and indentation already match", function()
    local buf = buffer("c")
    original_start(buf, "c")
    vim.bo[buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    local witness = buffer("javascript")
    local function restore()
      starts[buf], starts[witness] = nil, nil
      vim.api.nvim_exec_autocmds("SessionLoadPost", { group = "user_treesitter_session" })
      assert.is_true(vim.wait(1000, function()
        return starts[witness] ~= nil
      end))
    end
    restore()
    assert.is_nil(starts[buf])
    vim.bo[buf].indentexpr = ""
    restore()
    assert.equals(1, starts[buf])
    vim.bo[buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    vim.api.nvim_buf_call(buf, function()
      vim.cmd("noautocmd setlocal filetype=javascript")
    end)
    restore()
    assert.equals(1, starts[buf])
  end)

  it("restores visible buffers first and yields between hidden batches", function()
    local visible = buffer("javascript")
    local hidden = {}
    for _ = 1, 18 do
      hidden[#hidden + 1] = buffer("javascript")
    end
    local win = vim.api.nvim_get_current_win()
    local previous = vim.api.nvim_win_get_buf(win)
    vim.api.nvim_win_set_buf(win, visible)
    local scheduled, schedule, defer = {}, vim.schedule, vim.defer_fn
    vim.schedule = function(callback)
      scheduled[#scheduled + 1] = callback
    end
    vim.defer_fn = vim.schedule
    local ok, err = pcall(function()
      starts = {}
      vim.api.nvim_exec_autocmds("SessionLoadPost", { group = "user_treesitter_session" })
      table.remove(scheduled, 1)()
      assert.equals(1, starts[visible])
      for _, buf in ipairs(hidden) do
        assert.is_nil(starts[buf])
      end
      table.remove(scheduled, 1)()
      assert.is_nil(starts[hidden[#hidden]])
      -- A wipe between scheduled batches must not resurrect the buffer.
      vim.api.nvim_buf_delete(hidden[#hidden], { force = true })
      while #scheduled > 0 do
        table.remove(scheduled, 1)()
      end
      for i = 1, #hidden - 1 do
        assert.equals(1, starts[hidden[i]])
      end
      assert.is_nil(starts[hidden[#hidden]])
    end)
    vim.schedule, vim.defer_fn = schedule, defer
    vim.api.nvim_win_set_buf(win, previous)
    assert.is_true(ok, tostring(err))
  end)

  it("attaches all pending filetype aliases after their shared parser finishes", function()
    assert.equals("javascript", vim.treesitter.language.get_lang("javascriptreact"))
    local js, jsx = buffer("javascript"), buffer("javascriptreact")
    assert.equals(1, attempts)
    local previous_js, previous_jsx = starts[js], starts[jsx]
    installed = true
    completion(nil, true)
    assert.is_true(vim.wait(1000, function()
      return starts[js] == previous_js + 1 and starts[jsx] == previous_jsx + 1
    end))
  end)

  it("attaches startup-list buffers without submitting a second install", function()
    dofile("lua/plugins/treesitter.lua")[1].config(nil, { parsers = { "javascript" } })
    local js, jsx = buffer("javascript"), buffer("javascriptreact")
    assert.is_true(vim.wait(1000, function()
      return attempts > 0
    end))
    assert.equals(1, attempts)
    local previous_js, previous_jsx = starts[js], starts[jsx]
    installed = true
    completion(nil, false) -- a different language in a batch can fail
    assert.is_true(vim.wait(1000, function()
      return starts[js] == previous_js + 1 and starts[jsx] == previous_jsx + 1
    end))
  end)

  it("releases the shared parser indenter on a large reread", function()
    vim.treesitter.query.get = function()
      return {}
    end
    local js = buffer("javascript")
    assert.equals("v:lua.require'nvim-treesitter'.indentexpr()", vim.bo[js].indentexpr)
    vim.b[js].big_file = true
    vim.api.nvim_exec_autocmds("FileType", { buf = js, group = "user_treesitter" })
    assert.equals("", vim.bo[js].indentexpr)
    vim.bo[js].indentexpr = "CustomIndent()"
    vim.api.nvim_exec_autocmds("FileType", { buf = js, group = "user_treesitter" })
    assert.equals("CustomIndent()", vim.bo[js].indentexpr)
  end)

  it("does not start highlighting a large buffer when the shared parser finishes", function()
    local js = buffer("javascript")
    local big = buffer("javascriptreact")
    local previous_js, previous_big = starts[js], starts[big]
    vim.b[big].big_file = true
    installed = true
    completion(nil, true)
    assert.is_true(vim.wait(1000, function()
      return starts[js] == previous_js + 1
    end))
    assert.equals(previous_big, starts[big])
  end)
end)
