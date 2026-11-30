-- Bind state operations once, before selecting Rust. A failed write is never replayed.
return function(lib)
  local ffi = require("ffi")
  ffi.cdef([[
    char *scoper_state_v1(const char *, size_t);
    void scoper_state_free_v1(char *);
  ]])
  assert(lib.scoper_state_v1 and lib.scoper_state_free_v1, "missing Scoper state ABI")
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
