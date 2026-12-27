-- Each case gets its own Git repository. The session suite runs most work
-- in child editors, while the interactive suite also owns tabs and buffers.
local isolate = dofile("tests/fixtures/editor_environment.lua")
return function()
  local env = { REVIEW_TEST = vim.env.REVIEW_TEST or false }
  vim.env.REVIEW_TEST = nil
  isolate(vim.env, env)
  local root = vim.fn.tempname()
  local repo = root .. "/inner repo"
  local function restore_environment()
    -- Neovim removes its tempname tree on exit, after pending Gitsigns
    -- jobs have finished using these working directories.
    for name, value in pairs(env) do
      vim.env[name] = value or nil
    end
  end

  local function git(...)
    local result = vim.system({ "git", "-C", repo, ... }, { text = true }):wait(10000)
    assert.equals(0, result.code, result.stderr)
    return vim.trim(result.stdout)
  end

  local function write(path, text)
    assert.equals(0, vim.fn.writefile({ text }, repo .. "/" .. path))
  end

  -- No teardown owns the fixture until creation returns. A failure here
  -- cannot leave a caller's environment changed for the next case.
  local ok, err = xpcall(function()
    assert.equals(1, vim.fn.mkdir(repo, "p"))
    git("init", "-q", "-b", "main")
    git("config", "user.name", "Review")
    git("config", "user.email", "review@example.invalid")
    git("config", "commit.gpgsign", "false")
    git("config", "core.autocrlf", "false")
    write("a.txt", "base")
    write("b.txt", "other")
    git("add", ".")
    git("commit", "-qm", "base")
  end, debug.traceback)
  if not ok then
    restore_environment()
    vim.fn.delete(root, "rf")
    error(err)
  end

  local function spawn(phase)
    return vim.system({
      vim.v.progpath,
      "--headless",
      "-u",
      "NONE",
      "-i",
      "NONE",
      "-n",
      "-l",
      "tests/fixtures/git_review_session.lua",
      repo,
      phase,
    }, { text = true })
  end

  local function child(phase)
    local result = spawn(phase):wait(15000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, phase .. ": " .. result.stderr)
    if phase == "shutdown" or phase == "shutdown-ordinary" then
      assert.same({ "writer" }, vim.fn.readfile(repo .. "/.git/exit-writers"))
    end
  end

  return {
    root = root,
    repo = repo,
    write = write,
    git = git,
    restore_environment = restore_environment,
    spawn = spawn,
    child = child,
  }
end
