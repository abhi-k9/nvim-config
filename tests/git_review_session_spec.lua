local create_repo = dofile("tests/fixtures/git_review_repo.lua")

describe("Diffview+ session persistence", function()
  local fixture, repo, git, write, child

  before_each(function()
    fixture = create_repo()
    child = fixture.child
    repo, git, write = fixture.repo, fixture.git, fixture.write
  end)

  after_each(function()
    fixture.restore_environment()
  end)

  for _, phase in ipairs({ "delete", "delete-file" }) do
    it(
      "preserves real review, extra and ShaDa bytes on failure and retries via " .. phase,
      function()
        write("a.txt", "working copy")
        child(phase)
      end
    )
  end

  it("reports review write failures after publication and allows a retry", function()
    write("a.txt", "working copy")
    child("review-error")
  end)

  it("reports a rejected review listener after publishing the layout", function()
    write("a.txt", "working copy")
    child("redirect")
  end)

  it("keeps a native mksession review after closing it and exiting without a rewrite", function()
    write("a.txt", "working copy")
    child("native")
    local file = repo .. "/.git/native.vim.diffview.json"
    assert.equals(1, vim.fn.filereadable(file), "exit removed the saved review")
    assert.equals(1, #vim.json.decode(vim.fn.readfile(file)[1]).views)
  end)

  it("publishes and restores a review without touching a legacy writer's temporary file", function()
    write("a.txt", "working copy")
    local tmp = repo .. "/.git/sessions/Review.vim.diffview.json.tmp"
    vim.fn.mkdir(vim.fs.dirname(tmp), "p")
    assert.equals(0, vim.fn.writefile({ "other writer" }, tmp, "b"))
    child("save")
    assert.same({ "other writer" }, vim.fn.readfile(tmp, "b"))
    child("restore")
  end)

  it("ignores a mismatched companion without deleting it on restore", function()
    write("a.txt", "working copy")
    child("save")
    local file = repo .. "/.git/sessions/Review.vim.diffview.json"
    local review = vim.fn.readfile(file, "b")
    child("ordinary")
    -- Reproduce a script-only replacement, leaving the old companion behind.
    assert.equals(0, vim.fn.writefile(review, file, "b"))
    child("read-replaced")
    assert.same(review, vim.fn.readfile(file, "b"))
    assert.is_string(vim.json.decode(review[1]).session_sha256)
  end)

  it("still restores a legacy v1 review without a session digest", function()
    write("a.txt", "working copy")
    child("save")
    local file = repo .. "/.git/sessions/Review.vim.diffview.json"
    local review = vim.json.decode(vim.fn.readfile(file)[1])
    assert.equals(1, review.version)
    review.session_sha256 = nil
    assert.equals(0, vim.fn.writefile({ vim.json.encode(review) }, file))
    child("restore")
  end)

  for _, suffix in ipairs({ "", "-shared" }) do
    local source_kind = suffix == "" and "separate" or "shared"
    it("restores one review and one " .. source_kind .. " editing tab in a fresh editor", function()
      write("a.txt", "working copy")
      child("save" .. suffix)
      child("restore" .. suffix)
      assert.same({ "working copy" }, vim.fn.readfile(repo .. "/a.txt"))
      assert.equals("base", git("show", ":a.txt"))
    end)
  end

  for _, phase in ipairs({ "autosave", "autosave-hidden", "shutdown" }) do
    it("restores a live review from " .. phase .. " in a fresh editor", function()
      write("a.txt", "working copy")
      child(phase)
      child("restore")
      assert.same({ "working copy" }, vim.fn.readfile(repo .. "/a.txt"))
      assert.equals("base", git("show", ":a.txt"))
    end)
  end

  it("preserves a review through failed replacement and shutdown with its panels closed", function()
    write("a.txt", "working copy")
    child("save")
    local path = repo .. "/.git/sessions/Review.vim"
    local script = vim.fn.readfile(path, "b")
    local review = vim.fn.readfile(path .. ".diffview.json", "b")
    child("fail")
    assert.same(script, vim.fn.readfile(path, "b"))
    assert.same(review, vim.fn.readfile(path .. ".diffview.json", "b"))
    child("restore")
  end)

  for _, phase in ipairs({ "ordinary", "reuse", "shutdown-ordinary" }) do
    it(
      "does not resurrect a review after a fresh editor saves an ordinary layout via " .. phase,
      function()
        write("a.txt", "working copy")
        child("save")
        child(phase)
        child("read-ordinary")
      end
    )
  end
end)
