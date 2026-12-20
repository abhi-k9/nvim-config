describe("Diffview+ session replacement", function()
  local review_case = dofile("tests/fixtures/git_review_case.lua")

  review_case(
    "preserves a review through failed replacement and shutdown with its panels closed",
    function(fixture)
      fixture.child("save")
      local path = fixture.repo .. "/.git/sessions/Review.vim"
      local script = vim.fn.readfile(path, "b")
      local review = vim.fn.readfile(path .. ".diffview.json", "b")
      fixture.child("fail")
      assert.same(script, vim.fn.readfile(path, "b"))
      assert.same(review, vim.fn.readfile(path .. ".diffview.json", "b"))
      fixture.child("restore")
    end
  )

  for _, phase in ipairs({ "ordinary", "reuse", "shutdown-ordinary" }) do
    review_case(
      "does not resurrect a review after a fresh editor saves an ordinary layout via " .. phase,
      function(fixture)
        fixture.child("save")
        fixture.child(phase)
        fixture.child("read-ordinary")
      end
    )
  end
end)
