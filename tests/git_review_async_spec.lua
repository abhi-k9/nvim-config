local drain = dofile("tests/fixtures/drain.lua")
-- Hold only our revision probes. No clock sleeps or Git changes in this suite.
describe("Git review requests", function()
  local api = vim.api
  local input, system, notify, executable, buf, original, root
  local requests, notices, prompt
  local function compare(key, reply)
    vim.cmd.normal(vim.g.mapleader .. key)
    prompt(reply)
  end
  local function finish(index, result)
    requests[index].done(result)
    drain()
  end

  before_each(function()
    original = api.nvim_get_current_buf()
    buf = api.nvim_create_buf(true, false)
    root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/.git", "p")
    vim.fn.writefile({ "ref: refs/heads/main" }, root .. "/.git/HEAD")
    api.nvim_buf_set_name(buf, root .. "/[one] file.txt")
    api.nvim_set_current_buf(buf)
    input, system, notify, executable = vim.ui.input, vim.system, vim.notify, vim.fn.executable
    requests, notices = {}, {}
    vim.ui.input = function(_, callback)
      prompt = callback
    end
    vim.notify = function(text)
      table.insert(notices, text)
    end
    vim.system = function(cmd, opts, done)
      if cmd[1] == "git" and cmd[2] == "--no-optional-locks" and cmd[4] == root then
        table.insert(requests, { cmd = cmd, opts = opts, done = done })
        return {}
      end
      return system(cmd, opts, done)
    end
  end)

  after_each(function()
    vim.ui.input, vim.system, vim.notify, vim.fn.executable = input, system, notify, executable
    api.nvim_set_current_buf(original)
    api.nvim_buf_delete(buf, { force = true })
    vim.fn.delete(root, "rf")
  end)

  it("keeps invalid comparisons and staged reviews without Git cold", function()
    vim.cmd.normal(vim.g.mapleader .. "gD")
    compare("gf", nil)
    compare("gm", "--help")
    compare("gf", "main..topic")
    vim.fn.executable = function(name)
      if name == "git" then return 0 end
      return executable(name)
    end
    local count = #notices
    vim.cmd.normal(vim.g.mapleader .. "gi")
    assert.is_truthy(notices[count + 1]:find("not on PATH", 1, true))
    assert.equals(0, #requests)
    assert.is_nil(package.loaded.diffview)
  end)

  it("keeps invalid Normal and Visual history requests cold", function()
    vim.api.nvim_buf_set_name(buf, "")
    for _, chord in ipairs({ "<leader>gh", "<leader>gl", "V<leader>gh<Esc>" }) do
      vim.api.nvim_feedkeys(vim.keycode(chord), "mx", false)
      assert.is_nil(package.loaded.diffview)
      assert.is_truthy(notices[#notices]:find("ordinary named file", 1, true))
    end
    assert.equals(3, #notices)
  end)

  it("passes one argv revision, reports failures, and bounds slow probes", function()
    local ref = "bad | echo 'unsafe' $HOME"
    compare("gf", ref)
    assert.same({
      "git",
      "--no-optional-locks",
      "-C",
      root,
      "rev-parse",
      "--verify",
      "--end-of-options",
      ref .. "^{commit}",
    }, requests[1].cmd)
    assert.equals(10000, requests[1].opts.timeout)
    finish(1, { code = 128, signal = 0 })
    assert.is_truthy(notices[1]:find("resolve", 1, true))
    compare("gm", "main")
    finish(2, { code = 124, signal = 15 })
    assert.is_truthy(notices[2]:find("timed out", 1, true))
    assert.is_nil(package.loaded.diffview)
  end)

  it("drops a file comparison if the source changes during input or Git lookup", function()
    vim.cmd.normal(vim.g.mapleader .. "gf")
    api.nvim_set_current_line("new draft")
    prompt("HEAD")
    assert.equals(0, #requests)
    compare("gf", "HEAD")
    api.nvim_set_current_line("another edit")
    finish(1, { code = 128, signal = 0 })
    assert.same({}, notices)
    assert.is_nil(package.loaded.diffview)
  end)

  it("ignores duplicate input, superseded replies, closed requests and renamed sources", function()
    local success = { code = 0, signal = 0, stdout = string.rep("a", 40) }
    compare("gf", "HEAD")
    prompt("HEAD~")
    compare("gm", "main")
    assert.equals(2, #requests)
    finish(1, success)
    vim.cmd.normal(vim.g.mapleader .. "gD")
    finish(2, success)
    compare("gf", "HEAD")
    api.nvim_buf_set_name(buf, root .. "/replacement")
    finish(3, success)
    assert.equals(0, #notices)
    assert.is_nil(package.loaded.diffview)
  end)
end)
