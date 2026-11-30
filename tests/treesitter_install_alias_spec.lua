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
    vim.api.nvim_exec_autocmds("FileType", { buffer = buf, group = "user_treesitter" })
    return buf
  end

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
