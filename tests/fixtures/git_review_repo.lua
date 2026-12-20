-- Each case gets its own Git repository. The session suite runs most work
-- in child editors, while the interactive suite also owns tabs and buffers.
return function()
  local env = {}
  for _, name in ipairs({
    "REVIEW_TEST",
    "GIT_DIR",
    "GIT_WORK_TREE",
    "GIT_INDEX_FILE",
    "GIT_COMMON_DIR",
  }) do
    env[name] = vim.env[name] or false
    vim.env[name] = nil
  end
  local root = vim.fn.tempname()
  local repo = root .. "/inner repo"
  vim.fn.mkdir(repo, "p")

  local function git(...)
    local result = vim.system({ "git", "-C", repo, ... }, { text = true }):wait(10000)
    assert.equals(0, result.code, result.stderr)
    return vim.trim(result.stdout)
  end

  local function write(path, text)
    assert.equals(0, vim.fn.writefile({ text }, repo .. "/" .. path))
  end

  git("init", "-q", "-b", "main")
  git("config", "user.name", "Review")
  git("config", "user.email", "review@example.invalid")
  git("config", "commit.gpgsign", "false")
  git("config", "core.autocrlf", "false")
  write("a.txt", "base")
  write("b.txt", "other")
  git("add", ".")
  git("commit", "-qm", "base")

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

  local function restore_environment()
    -- Neovim removes its tempname tree on exit, after pending Gitsigns
    -- jobs have finished using these working directories.
    for name, value in pairs(env) do
      vim.env[name] = value or nil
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
