describe("Diffview+ session persistence", function()
  local review_case = dofile("tests/fixtures/git_review_case.lua")

  for _, phase in ipairs({ "delete", "delete-file" }) do
    review_case(
      "preserves real review, extra and ShaDa bytes on failure and retries via " .. phase,
      function(fixture)
        fixture.child(phase)
      end
    )
  end

  review_case(
    "reports review write failures after publication and allows a retry",
    function(fixture)
      fixture.child("review-error")
    end
  )

  review_case("reports a rejected review listener after publishing the layout", function(fixture)
    fixture.child("redirect")
  end)

  review_case(
    "keeps a native mksession review after closing it and exiting without a rewrite",
    function(fixture)
      fixture.child("native")
      local file = fixture.repo .. "/.git/native.vim.diffview.json"
      assert.equals(1, vim.fn.filereadable(file), "exit removed the saved review")
      assert.equals(1, #vim.json.decode(vim.fn.readfile(file)[1]).views)
    end
  )

  review_case(
    "publishes and restores a review without touching a legacy writer's temporary file",
    function(fixture)
      local tmp = fixture.repo .. "/.git/sessions/Review.vim.diffview.json.tmp"
      vim.fn.mkdir(vim.fs.dirname(tmp), "p")
      assert.equals(0, vim.fn.writefile({ "other writer" }, tmp, "b"))
      fixture.child("save")
      assert.same({ "other writer" }, vim.fn.readfile(tmp, "b"))
      fixture.child("restore")
    end
  )

  review_case("ignores a mismatched companion without deleting it on restore", function(fixture)
    fixture.child("save")
    local file = fixture.repo .. "/.git/sessions/Review.vim.diffview.json"
    local review = vim.fn.readfile(file, "b")
    fixture.child("ordinary")
    -- Reproduce a script-only replacement, leaving the old companion behind.
    assert.equals(0, vim.fn.writefile(review, file, "b"))
    fixture.child("read-replaced")
    assert.same(review, vim.fn.readfile(file, "b"))
    assert.is_string(vim.json.decode(review[1]).session_sha256)
  end)

  review_case("still restores a legacy v1 review without a session digest", function(fixture)
    fixture.child("save")
    local file = fixture.repo .. "/.git/sessions/Review.vim.diffview.json"
    local review = vim.json.decode(vim.fn.readfile(file)[1])
    assert.equals(1, review.version)
    review.session_sha256 = nil
    assert.equals(0, vim.fn.writefile({ vim.json.encode(review) }, file))
    fixture.child("restore")
  end)
end)
