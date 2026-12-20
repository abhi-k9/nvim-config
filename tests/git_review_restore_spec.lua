describe("Diffview+ session restore", function()
  local review_case = dofile("tests/fixtures/git_review_case.lua")

  for _, suffix in ipairs({ "", "-shared" }) do
    local source_kind = suffix == "" and "separate" or "shared"
    review_case(
      "restores one review and one " .. source_kind .. " editing tab in a fresh editor",
      function(fixture)
        fixture.child("save" .. suffix)
        fixture.child("restore" .. suffix)
        assert.same({ "working copy" }, vim.fn.readfile(fixture.repo .. "/a.txt"))
        assert.equals("base", fixture.git("show", ":a.txt"))
      end
    )
  end

  for _, phase in ipairs({ "autosave", "autosave-hidden", "shutdown" }) do
    review_case("restores a live review from " .. phase .. " in a fresh editor", function(fixture)
      fixture.child(phase)
      fixture.child("restore")
      assert.same({ "working copy" }, vim.fn.readfile(fixture.repo .. "/a.txt"))
      assert.equals("base", fixture.git("show", ":a.txt"))
    end)
  end
end)
