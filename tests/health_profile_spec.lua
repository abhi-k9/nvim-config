describe("config health in isolated editors", function()
  local function run(fixture, expected)
    local command = {
      vim.v.progpath,
      "--headless",
      "--noplugin",
      "-i",
      "NONE",
      "-u",
      "NONE",
      "-l",
      "tests/fixtures/" .. fixture .. ".lua",
    }
    local result = vim.system(command, { text = true }):wait(30000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, result.stderr)
    assert.is_truthy(result.stdout:find(expected, 1, true))
  end

  it("checks real local receipts, live handles, external tools and unavailable metadata", function()
    run("health_registry", "verified disposable Mason health profiles")
  end)

  it("reports all fresh requirements without starting the bridge or refreshing Mason", function()
    run("health_profile", "all requirements accounted for")
  end)
end)
