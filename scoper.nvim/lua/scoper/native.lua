-- From abhi-k9/scoper d10f046, adapters/neovim/native.lua. Call load() with a trusted absolute installation path.
local ffi = require("ffi")
ffi.cdef([[
unsigned int scoper_matcher_abi(void);
void *scoper_matcher_new(const char *, size_t, const char *, size_t, char *, size_t);
int scoper_matcher_test(const void *, const char *, size_t, bool);
void scoper_matcher_free(void *);
]])

local M = {}
function M.open(path)
  assert(type(path) == "string", "expected a native library path")
  local spelling = path:gsub("\\", "/")
  if vim.fn.has("win32") == 1 then
    assert(
      spelling:match("^%a:/") or spelling:match("^//[^/]+/[^/]+"),
      "expected an absolute library path"
    )
  else
    assert(path:sub(1, 1) == "/", "expected an absolute library path")
  end
  local lib = ffi.load(path)
  assert(lib.scoper_matcher_abi() == 1, "incompatible Scoper matcher ABI")
  return lib
end

function M.matcher(lib)
  assert(lib.scoper_matcher_free and lib.scoper_matcher_test, "missing matcher exports")
  return function(root, snapshot)
    local source = vim.json.encode(snapshot)
    local err = ffi.new("char[1024]")
    local ptr = lib.scoper_matcher_new(root, #root, source, #source, err, 1024)
    if ptr == nil then error(ffi.string(err), 2) end
    local owner = ffi.gc(ptr, function(p)
      lib.scoper_matcher_free(p)
    end)
    local function test(candidate, directory)
      assert(type(candidate) == "string", "expected a path string")
      local value = lib.scoper_matcher_test(owner, candidate, #candidate, directory)
      assert(value >= 0, "expected a nonempty UTF-8 path without NUL")
      return value == 1
    end
    return {
      matches = function(candidate)
        return test(candidate, false)
      end,
      excluded_directory = function(candidate)
        return test(candidate, true)
      end,
    }
  end
end

return M
