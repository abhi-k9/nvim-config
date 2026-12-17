local barrier = dofile("tests/fixtures/barrier.lua")

describe("child file publication", function()
  local root, ready
  before_each(function()
    root = vim.fn.tempname()
    assert.equals(1, vim.fn.mkdir(root, "p"))
    ready = root .. "/ready"
  end)
  after_each(function()
    vim.fn.delete(root, "rf")
  end)

  it("keeps the signal private between file creation and the first byte", function()
    local write, visible = vim.fn.writefile
    vim.fn.writefile = function(lines, path)
      assert.equals(0, write({}, path, "b"))
      visible = vim.fn.filereadable(ready)
      return write(lines, path)
    end
    local ok, err = pcall(barrier.publish, ready, "active layout.vim")
    vim.fn.writefile = write
    assert.is_true(ok, err)
    assert.equals(0, visible)
    assert.same({ "active layout.vim" }, vim.fn.readfile(ready))
  end)

  it("reports failed publication and removes the temporary sibling", function()
    assert.equals(1, vim.fn.mkdir(ready))
    assert.has_error(function()
      barrier.publish(ready, "ready")
    end)
    assert.same({ "ready" }, vim.fn.readdir(root))
    assert.equals(1, vim.fn.isdirectory(ready))
  end)

  it("reports an early child failure including its diagnostic", function()
    local job = vim.system(
      { vim.v.progpath, "--headless", "-u", "NONE", "-i", "NONE", "-l", "-" },
      {
        stdin = 'error("failed before publication")',
        text = true,
      }
    )
    local ok, err = pcall(barrier.await, job, ready, 5000)
    local result = job:wait(5000)
    assert.equals(0, result.signal)
    assert.equals(1, result.code)
    assert.is_false(ok)
    assert.matches("failed before publication", tostring(err))
  end)
end)
