local rpc = dofile("tests/fixtures/embedded.lua")

describe("embedded editor synchronization", function()
  local editor
  before_each(function()
    editor = rpc.start({ vim.v.progpath, "--embed", "--headless", "-u", "NONE", "-i", "NONE" })
  end)

  after_each(function()
    rpc.stop(editor)
    editor = nil
  end)

  it("waits through absent and false replies and returns the first matching value", function()
    local label = rpc.wait_for(
      editor,
      [[
      calls = (calls or 0) + 1
      if calls == 1 then return nil end
      if calls == 2 then return false end
      return "label-" .. calls
    ]],
      1000,
      1
    )
    assert.equals("label-3", label)
    assert.equals(3, rpc.eval(editor, "return calls"))
  end)

  it("surfaces child errors without polling past them", function()
    local ok, err =
      pcall(rpc.wait_for, editor, [[calls = (calls or 0) + 1; error("child failed")]], 1000, 1)
    assert.is_false(ok)
    assert.matches("child failed", tostring(err))
    assert.equals(1, rpc.eval(editor, "return calls"))
  end)
end)
