describe("swap directory inventory", function()
  local dir, directory, swapinfo, scandir
  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    directory, swapinfo, scandir = vim.o.directory, vim.fn.swapinfo, vim.uv.fs_scandir
  end)

  after_each(function()
    vim.o.directory, vim.fn.swapinfo, vim.uv.fs_scandir = directory, swapinfo, scandir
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
