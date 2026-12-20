describe("repository layout guard in a source archive", function()
  local archive

  after_each(function()
    if archive then vim.fn.delete(archive, "rf") end
  end)

  it("ignores private local files and offline seeds but reports omitted source files", function()
    -- Export an index snapshot without .git, as the pre-commit hook does.
    -- Overlay the working guard so an unstaged fix is exercised too.
    if vim.fn.isdirectory(".git") == 0 and vim.fn.filereadable(".git") == 0 then
      pending("requires a Git checkout to build the source archive fixture")
      return
    end
    archive = vim.fn.tempname()
    vim.fn.mkdir(archive, "p")
    local exported =
      vim.system({ "git", "checkout-index", "--all", "--prefix=" .. archive .. "/" }):wait()
    assert.equals(0, exported.code, exported.stderr)
    assert(vim.uv.fs_copyfile("scripts/check-docs.sh", archive .. "/scripts/check-docs.sh"))
    local function check()
      return vim.system({ "sh", "scripts/check-docs.sh" }, { cwd = archive, text = true }):wait()
    end
    for _, name in ipairs({
      "nvim.log",
      ".env",
      ".env.local",
      ".nvim-offline.lock",
      "diagnostic_20261220_000000_42.txt",
      "diagnostic-share_20261220_000000.txt",
      "local.lua.old",
      "local.json.bak.1",
      "local.lua.bak",
      "local.json.bak",
      "nvim-offline-seed_linux-x64_lock-12345678.tar.gz",
      "nvim-offline-seed_linux-x64_lock-12345678.tar.gz.sha256",
      "nvim-offline-seed_windows-x64_lock-12345678.zip",
      "nvim-offline-seed_windows-x64_lock-12345678.zip.sha256",
    }) do
      vim.fn.writefile({}, archive .. "/" .. name)
    end
    local result = check()
    assert.equals(0, result.code, result.stderr)
    vim.fn.writefile({ "return {}" }, archive .. "/omitted.lua")
    result = check()
    assert.equals(1, result.code)
    assert.is_truthy(result.stderr:find("layout tree is missing: omitted.lua", 1, true))
  end)
end)
