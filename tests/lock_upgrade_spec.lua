-- A missing plugin triggers Lazy's install step *before* :Lazy restore.
-- Use the pinned manager and only local Git remotes, including in CI.
describe("restoring a pulled lockfile", function()
  it("keeps newer pins when installing a missing plugin over an old profile", function()
    local result = vim
      .system({
        vim.v.progpath,
        "--headless",
        "--noplugin",
        "-u",
        "NONE",
        "-i",
        "NONE",
        "-l",
        "tests/fixtures/lock_upgrade.lua",
      }, { text = true })
      :wait(30000)
    assert.equals(0, result.signal, result.stderr .. result.stdout)
    assert.equals(0, result.code, result.stderr .. result.stdout)
  end)
end)
