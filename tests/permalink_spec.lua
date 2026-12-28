local fixture = dofile("tests/fixtures/git_review_repo.lua")
describe("Git permalink actions", function()
  local api = vim.api
  local f, buf, saved, opened, message, choices, choose, notice
  local name = "a b#%[1].cpp"
  before_each(function()
    f = fixture()
    f.git("remote", "add", "origin", "https://alice:secret@github.com/example/project.git")
    vim.fn.mkdir(f.repo .. "/src")
    vim.fn.writefile({ "one", "two", "three" }, f.repo .. "/src/" .. name)
    f.git("add", ".")
    f.git("commit", "-qm", "file")
    vim.cmd.edit(vim.fn.fnameescape(f.repo .. "/src/" .. name))
    buf = api.nvim_get_current_buf()
    saved = {
      open = vim.ui.open,
      notify = vim.notify,
      select = vim.ui.select,
      has = vim.fn.has,
      reg = vim.fn.getreginfo("0"),
    }
    opened, message, choices, choose, notice = nil, nil, nil, nil, {}
    vim.fn.has = function(feature, ...)
      if feature == "clipboard" then return 0 end
      return saved.has(feature, ...)
    end
    vim.notify = function(text)
      notice[#notice + 1] = text
      message = text
    end
    vim.ui.open = function(url)
      opened = url
      return {}
    end
    vim.ui.select = function(items, _, cb)
      choices, choose = items, cb
    end
    vim.fn.setreg("0", "untouched")
  end)
  after_each(function()
    vim.ui.open, vim.notify, vim.ui.select, vim.fn.has =
      saved.open, saved.notify, saved.select, saved.has
    vim.fn.setreg("0", saved.reg)
    api.nvim_buf_delete(buf, { force = true })
    f.restore_environment()
  end)
  local function press(keys, ready)
    api.nvim_feedkeys(keys, "mx", false)
    assert(vim.wait(4000, ready), vim.inspect(notice))
    assert.is_nil(vim.inspect({ choices, notice, opened }):find("secret", 1, true))
  end

  it(
    "copies escaped paths and reverse selections at detached HEAD without opening a URL",
    function()
      f.git("checkout", "-q", "--detach")
      press("3GVk gy", function()
        return vim.fn.getreg("0") ~= "untouched"
      end)
      assert.equals(
        "https://github.com/example/project/blob/"
          .. f.git("rev-parse", "HEAD")
          .. "/src/a%20b%23%25%5B1%5D.cpp#L2-L3",
        vim.fn.getreg("0")
      )
      assert.is_nil(opened)
    end
  )
  it("offers sanitized choices, warns about edits and opens only on explicit selection", function()
    f.git("remote", "add", "upstream", "git@gitlab.com:org/sub/project.git")
    f.git("remote", "add", "invalid", "https://github.com.bad/secret/repo")
    api.nvim_set_current_line("draft")
    press(" gY", function()
      return choices ~= nil
    end)
    assert.equals(2, #choices)
    assert.is_nil(opened)
    assert.is_truthy(table.concat(notice):find("HEAD"))
    for _, url in ipairs(choices) do
      if url:find("gitlab") then choose(url) end
    end
    assert.is_truthy(opened:find("https://gitlab.com/org/sub/project/-/blob/", 1, true))
    assert.is_truthy(opened:find("#L1-1", 1, true))
    assert.equals("untouched", vim.fn.getreg("0"))
  end)
  it("never uses partial output from an interrupted Git command", function()
    local system, calls = vim.system, 0
    vim.system = function(argv, opts, callback)
      if argv[2] ~= "--literal-pathspecs" then return system(argv, opts, callback) end
      calls = calls + 1
      callback({ code = 0, signal = 15, stdout = string.rep("a", 40) })
    end
    local ok, err = pcall(function()
      require("config.permalink")(false)
      dofile("tests/fixtures/drain.lua")()
    end)
    vim.system = system
    assert(ok, err)
    assert.equals("No local Git commit", message)
    assert.equals(1, calls)
    assert.equals("untouched", vim.fn.getreg("0"))
  end)
  it("rejects invalid remotes and untracked files", function()
    f.git("remote", "set-url", "origin", "https://github.com/example/project?token=secret")
    press(" gy", function()
      return message and message:find("supported Git")
    end)
    api.nvim_buf_set_name(buf, f.repo .. "/new.cpp")
    press(" gy", function()
      return message and message:find("regular file")
    end)
    assert.equals("untouched", vim.fn.getreg("0"))
    assert.is_nil(opened)
  end)
  it("ignores canceled or stale repository choices and detects disk-only changes", function()
    f.git("remote", "add", "mirror", "https://bitbucket.org/example/mirror")
    vim.fn.writefile({ "different" }, api.nvim_buf_get_name(buf))
    -- Finish the external reload before requesting a permalink. Otherwise
    -- a later checktime can change the buffer revision while Git runs and
    -- correctly cancel the very picker this test is waiting for.
    vim.cmd("checktime " .. buf)
    assert.is_false(vim.bo[buf].modified)
    press(" gy", function()
      return choices ~= nil
    end)
    assert.is_truthy(table.concat(notice):find("HEAD"))
    choose(nil)
    assert.equals("untouched", vim.fn.getreg("0"))
    choose(choices[1])
    assert.equals("untouched", vim.fn.getreg("0"))
    choices = nil
    press(" gY", function()
      return choices ~= nil
    end)
    api.nvim_set_current_line("edit")
    choose(choices[1])
    assert.is_nil(opened)
  end)
end)
