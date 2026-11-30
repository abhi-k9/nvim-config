describe("README layout guard in a source archive", function()
  local archive

  after_each(function()
    if archive then vim.fn.delete(archive, "rf") end
  end)

  it("ignores Neovim's root log and reports an omitted root source file", function()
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
    vim.fn.writefile({}, archive .. "/nvim.log")
    local result = check()
    assert.equals(0, result.code, result.stderr)
    vim.fn.writefile({ "return {}" }, archive .. "/omitted.lua")
    result = check()
    assert.equals(1, result.code)
    assert.is_truthy(result.stderr:find("README layout tree is missing: omitted.lua", 1, true))
  end)
end)
