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
  local fzy = require("neo-tree.sources.common.filters.filter_fzy")
  local old = fzy.has_match
  local job = vim.fn.jobstart
  local diag = {}
  local function hex(s)
    return (s:gsub("[^ -~]", function(c)
      return ("<%02x>"):format(c:byte())
    end))
  end
  fzy.has_match = function(n, h)
    local ok = old(n, h)
    diag[#diag + 1] = { hex(n), hex(h), ok, tostring(fzy.score(n, h)), hex(n:lower()) }
    return ok
  end
  vim.fn.jobstart = function(args, params)
    local stdout = params.on_stdout
    diag[#diag + 1] = { args, params.cwd }
    params.on_stdout = function(j, data, ...)
      diag[#diag + 1] = hex(table.concat(data, "|"))
      return stdout(j, data, ...)
    end
    return job(args, params)
  end
  filter.fzy_sort_files(opts, { find_command = command })
  vim.fn.jobstart = job
  assert(
    vim.wait(5000, function()
      return done ~= false
    end, 10),
    command .. " timed out"
  )
  fzy.has_match = old
  assert(done == 0, command .. " exited with " .. tostring(done))
  assert(
    vim.deep_equal({ expected }, result),
    command .. " returned " .. vim.inspect({ result, diag })
  )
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
