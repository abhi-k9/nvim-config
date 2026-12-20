-- Load inside a persistence spec's describe block. Every case gets its own
-- dirty repository and restores the Git environment even if a child fails.
local create_repo = dofile("tests/fixtures/git_review_repo.lua")
local fixture

before_each(function()
  fixture = create_repo()
  fixture.write("a.txt", "working copy")
end)

after_each(function()
  fixture.restore_environment()
end)

return function(name, check)
  it(name, function()
    check(fixture)
  end)
end
