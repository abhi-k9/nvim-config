local redact = require("config.diagnostics").redact

describe("diagnostic redaction of shared tables", function()
  it("copies both siblings", function()
    local shared = { label = "same" }
    local result = redact({ a = shared, b = shared })
    assert.same({ a = { label = "same" }, b = { label = "same" } }, result)
  end)

  it("uses each path's redaction rules and preserves real cycles in the input", function()
    local shared = { label = "sample", api_key = "synthetic" }
    shared.self = shared
    local public, private = { public = shared }, { env = shared }
    local visible = { label = "sample", api_key = "<redacted>", self = "<cycle>" }
    local hidden = { label = "<redacted>", api_key = "<redacted>", self = "<cycle>" }

    for _, branches in ipairs({ { public, private }, { private, public } }) do
      -- Nest each path under a separate array entry to exercise both visit orders.
      local result = redact(branches)
      for i, branch in ipairs(branches) do
        assert.same(branch.public and { public = visible } or { env = hidden }, result[i])
      end
    end
    assert.equals("sample", shared.label)
    assert.equals("synthetic", shared.api_key)
    assert.is_true(shared.self == shared and public.public == shared and private.env == shared)
  end)
end)
