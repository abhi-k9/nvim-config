-- Optional ABI in the matched Stage 6 library. Older installations keep the
-- versioned CLI transport for state. A failed write is never replayed.
return function(library)
  local ffi = require("ffi")
  ffi.cdef([[
    char *scoper_state_v1(const char *, size_t);
    void scoper_state_free_v1(char *);
  ]])
  local lib = ffi.load(library)
  local available = pcall(function()
    return lib.scoper_state_v1, lib.scoper_state_free_v1
  end)
  if not available then return nil end
  return function(root, op, input, expected)
    local data = vim.json.encode({
      project_root = root,
      op = op,
      input = input or vim.empty_dict(),
      if_version = expected,
      legacy_dir = vim.fn.stdpath("data") .. "/scoper",
    })
    local ptr = lib.scoper_state_v1(data, #data)
    assert(ptr ~= nil, "native transaction returned no reply")
    local payload = ffi.string(ptr)
    lib.scoper_state_free_v1(ptr)
    local reply = vim.json.decode(payload)
    if reply.error then return nil, reply.error.message, reply.error.code end
    return assert(reply.result)
  end
end
