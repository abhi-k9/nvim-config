-- Exercise the installed plugin with the platform's real search command.
-- The native UI smoke also runs on systems without fd.
local filter = require("neo-tree.sources.filesystem.lib.filter_external")
local root = vim.fn.tempname()
vim.fn.mkdir(root, "p")
local function search(command, term, expected)
  local result, done = {}, false
  local opts = {
    path = root,
    term = term,
    filtered_items = { visible = true },
    on_insert = function(_, path)
      result[#result + 1] = vim.fn.fnamemodify(path, ":t")
    end,
    on_exit = function(code)
      done = code
    end,
  }
  filter.fzy_sort_files(opts, { find_command = command })
  assert(
    vim.wait(5000, function()
      return done ~= false
    end, 10),
    command .. " timed out"
  )
  if command == "where" and done ~= 0 then
    local diagnostics = {}
    for _, path in ipairs({ root .. "\\", root, "." }) do
      for _, pattern in ipairs({ "*", "*.*" }) do
        local run = vim
          .system({ "where", "/r", path, pattern }, { cwd = root, text = true })
          :wait(5000)
        diagnostics[#diagnostics + 1] = { path, pattern, run.code, run.stderr, run.stdout }
      end
    end
    error(vim.inspect(diagnostics))
  end
  assert(done == 0, command .. " exited with " .. tostring(done))
  assert(vim.deep_equal({ expected }, result), command .. " returned " .. vim.inspect(result))
end

local ok, err = pcall(function()
  local cpp = "C++ [test].cpp"
  vim.fn.writefile({}, root .. "/" .. cpp)
  vim.fn.writefile({}, root .. "/C test.cpp")
  local windows = vim.fn.has("win32") == 1
  local fallback = windows and "where" or "find"
  search(fallback, "[t c++", cpp)
  local cjk = "界面.txt"
  vim.fn.writefile({}, root .. "/" .. cjk)
  if not windows then search("find", "界", cjk) end
  for _, command in ipairs({ "fd", "fdfind" }) do
    if vim.fn.executable(command) == 1 then search(command, "界", cjk) end
  end
end)
filter.cancel()
vim.fn.delete(root, "rf")
assert(ok, tostring(err))
