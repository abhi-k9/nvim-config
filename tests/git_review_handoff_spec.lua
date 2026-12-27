-- Multi-editor saves and restarts have their own process and timeout budget.
-- Keep the parent free of the review UI so its callbacks cannot race teardown.
local barrier = dofile("tests/fixtures/barrier.lua")
local create_repo = dofile("tests/fixtures/git_review_repo.lua")

describe("Diffview+ editor handoffs", function()
  local fixture, repo, write, spawn, child

  before_each(function()
    fixture = create_repo()
    repo, write = fixture.repo, fixture.write
    spawn, child = fixture.spawn, fixture.child
  end)

  after_each(function()
    fixture.restore_environment()
  end)

  if vim.fn.has("linux") == 1 then
    local supervisor = vim.fn.fnamemodify("tests/fixtures/restart_editor.py", ":p")
    for _, mode in ipairs({ "review", "named", "ordinary", "timeout", "draft" }) do
      local outcome = (mode == "timeout" or mode == "draft") and "skips restore" or "restores tabs"
      it(outcome .. " after a delayed ZR save (" .. mode .. ")", function()
        write("a.txt", "working copy")
        local init = vim.fn.fnamemodify("tests/fixtures/session_restart.lua", ":p")
        local result = vim
          .system({
            "python3",
            supervisor,
            vim.v.progpath,
            "--headless",
            "-n",
            "-i",
            "NONE",
            "-u",
            init,
          }, {
            cwd = repo,
            env = { RESTART_MODE = mode },
            text = true,
          })
          :wait(30000)
        assert.equals(0, result.signal, result.stderr)
        assert.equals(0, result.code, result.stderr)
        -- The supervisor waits for both editors. No report can arrive later.
        local report = repo .. "/.git/restarted"
        assert.equals(1, vim.fn.filereadable(report), result.stderr)
        assert.same({ "passed" }, vim.fn.readfile(report))
        assert.same(
          { "writer", "SessionWritePre", "SessionWritePost" },
          vim.fn.readfile(repo .. "/.git/events")
        )
      end)
    end
  end

  local function overlap(older, newer)
    write("a.txt", "working copy")
    local job = spawn(older)
    local ok, err = xpcall(function()
      assert.equals("ready", barrier.await(job, repo .. "/.git/ready", 5000))
      child(newer)
    end, debug.traceback)
    write(".git/go", "go")
    local result = job:wait(10000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, older .. ": " .. result.stderr)
    assert.is_true(ok, tostring(err))
  end

  it("keeps an ordinary save made during the old review editor's VimLeavePre", function()
    overlap("hold-review", "ordinary")
    assert.is_nil(vim.uv.fs_stat(repo .. "/.git/sessions/Review.vim.diffview.json"))
    child("read-ordinary")
  end)

  it("keeps the newer review while an earlier post-write callback finishes", function()
    overlap("hold-ordinary", "save")
    child("restore")
  end)

  it("never attaches a delayed review to a replacement layout", function()
    overlap("hold-publishing-review", "ordinary")
    assert.is_nil(vim.uv.fs_stat(repo .. "/.git/sessions/Review.vim.diffview.json"))
    child("read-ordinary")
  end)

  it("never recreates a deleted review from a delayed writer", function()
    overlap("hold-publishing-review", "remove")
    local path = repo .. "/.git/sessions/Review.vim"
    assert.is_nil(vim.uv.fs_stat(path))
    assert.is_nil(vim.uv.fs_stat(path .. ".diffview.json"))
  end)
end)
