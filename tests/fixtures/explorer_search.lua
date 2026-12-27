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
  assert(done == 0, command .. " exited with " .. tostring(done))
  if command == "where" and not vim.deep_equal({ expected }, result) then
    local diag = { term, vim.fn.readdir(root) }
    for _, args in ipairs({
      { "where", "/r", ".", "*" },
      { "cmd.exe", "/d", "/c", "chcp 65001 >nul & where /r . *" },
      { "cmd.exe", "/d", "/u", "/c", "dir /b /s /a:-d" },
    }) do
      local out = vim.system(args, { cwd = root }):wait(5000)
      local bytes = (out.stdout or ""):gsub("[^ -~]", function(c)
        return ("<%02x>"):format(c:byte())
      end)
      diag[#diag + 1] = { args[1], out.code, bytes, out.stderr }
    end
    error(vim.inspect(diag))
  end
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
  search(fallback, "界", cjk)
  for _, command in ipairs({ "fd", "fdfind" }) do
    if vim.fn.executable(command) == 1 then search(command, "界", cjk) end
  end
end)
filter.cancel()
vim.fn.delete(root, "rf")
assert(ok, tostring(err))
