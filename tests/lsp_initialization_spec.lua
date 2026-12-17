describe("first language-server initialization", function()
  local function run(scenario)
    local result = vim
      .system({
        vim.v.progpath,
        "--headless",
        "--noplugin",
        "-u",
        "NONE",
        "-l",
        "tests/fixtures/lsp_initialization.lua",
        scenario,
      }, { text = true })
      :wait(10000)
    assert.are.equal(0, result.signal, result.stderr)
    assert.are.equal(0, result.code, result.stderr)
    return result.stdout
  end

  it("configures overrides and completion before Mason can enable servers", function()
    assert.is_truthy(run("bridge"):find("settings and capabilities ready", 1, true))
  end)

  it("can load client configuration without starting Mason", function()
    assert.is_truthy(run("client-only"):find("independent LSP settings ready", 1, true))
  end)
end)
