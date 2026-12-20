describe("swap directory inventory", function()
  local dir, directory, swapinfo, scandir, stat
  before_each(function()
    stat = vim.uv.fs_stat
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    directory, swapinfo, scandir = vim.o.directory, vim.fn.swapinfo, vim.uv.fs_scandir
  end)

  after_each(function()
    vim.o.directory, vim.fn.swapinfo, vim.uv.fs_scandir = directory, swapinfo, scandir
    vim.uv.fs_stat = stat
    vim.fn.delete(dir, "rf")
  end)

  it("visits each configured directory and swap header once per inventory", function()
    vim.o.directory = table.concat({ dir .. "//", dir, dir .. "/" }, ",")
    local scans, headers = 0, 0
    vim.uv.fs_scandir = function(path)
      scans = scans + 1
      return scandir(path)
    end
    vim.fn.swapinfo = function(path)
      headers = headers + 1
      return swapinfo(path)
    end
    for i = 1, 32 do
      vim.fn.writefile({ "unreadable" }, dir .. "/" .. i .. ".swp")
    end
    local list, dirs = require("config.autocmds.swap").inventory()
    assert.same({ 1, 32 }, { scans, headers })
    assert.same({ vim.fs.normalize(dir) }, dirs)
    assert.equals(32, #list)
  end)

  it("matches absolute swap paths without looking up the account", function()
    vim.o.directory = dir .. "//"
    local filename = dir .. "/document"
    for i = 1, 100 do
      vim.fn.writefile({}, dir .. "/" .. i .. ".swp")
    end
    vim.fn.swapinfo = function()
      return { fname = filename }
    end
    local read, calls = vim.uv.os_get_passwd, 0
    vim.uv.os_get_passwd = function()
      calls = calls + 1
      return read()
    end
    local ok, matches = pcall(require("config.swap").swaps_for, filename)
    vim.uv.os_get_passwd = read
    assert.is_true(ok, tostring(matches))
    assert.equals(100, #matches)
    assert.equals(0, calls)
  end)

  it("only probes metadata for unreadable swap headers", function()
    vim.o.directory = dir .. "//"
    vim.fn.writefile({ "ok" }, dir .. "/valid.swp")
    vim.fn.writefile({}, dir .. "/empty.swp")
    local old = os.time() - 120
    assert(vim.uv.fs_utime(dir .. "/empty.swp", old, old))
    vim.fn.swapinfo = function(path)
      if path:match("valid%.swp$") then
        return { pid = vim.fn.getpid(), host = vim.fn.hostname():sub(1, 39) }
      end
      return swapinfo(path)
    end
    local probes, kinds = {}, {}
    vim.uv.fs_stat = function(path, ...)
      if path:match("%.swp$") then probes[#probes + 1] = vim.fs.basename(path) end
      return stat(path, ...)
    end
    for _, entry in ipairs(require("config.autocmds.swap").inventory()) do
      kinds[vim.fs.basename(entry.swap)] = entry.kind
    end
    assert.same({ ["empty.swp"] = "empty", ["valid.swp"] = "own" }, kinds)
    assert.same({ "empty.swp" }, probes)
  end)

  it("passes a filesystem root intact to the scanner", function()
    local root = dir
    while vim.fs.dirname(root) ~= root do
      root = vim.fs.dirname(root)
    end
    vim.o.directory = root
    local seen
    vim.uv.fs_scandir = function(path)
      seen = path
    end
    require("config.autocmds.swap").inventory()
    assert.equals(vim.fs.normalize(root), seen)
  end)
end)
