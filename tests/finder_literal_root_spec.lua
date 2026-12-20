describe("finder mapping project roots", function()
  local root, old_variable, old_notify, notices, opened
  local old_builtin
  local Settings = require("config.settings")

  before_each(function()
    root = vim.fs.normalize(vim.fn.tempname(), { plain = true })
    for _, name in ipairs({ "$B06_PROJECT", "other", "price$" }) do
      vim.fn.mkdir(root .. "/" .. name, "p")
    end
    old_variable, vim.env.B06_PROJECT = vim.env.B06_PROJECT, "other"
    old_notify, notices, opened = vim.notify, {}, {}
    vim.notify = function(message)
      table.insert(notices, message)
    end
    old_builtin = package.loaded["telescope.builtin"]
    package.loaded["telescope.builtin"] = setmetatable({}, {
      __index = function()
        return function(opts)
          table.insert(opened, opts.cwd)
        end
      end,
    })
  end)

  after_each(function()
    package.loaded["telescope.builtin"] = old_builtin
    vim.notify, vim.env.B06_PROJECT = old_notify, old_variable
    Settings.reset()
    vim.fn.delete(root, "rf")
  end)

  local function invoke(directory)
    Settings.configure({ search = { root = directory } })
    for _, key in ipairs(require("plugins.finder")[1].keys) do
      if key[1]:match("^<leader>fv?[fgw]$") then key[2]() end
    end
  end

  it("keeps both search profiles from searching an expanded sibling", function()
    invoke(root .. "/$B06_PROJECT")
    assert.same({}, opened)
    assert.equals(6, #notices)
    assert.is_truthy(notices[1]:find("$B06_PROJECT", 1, true))
  end)

  local posix_it = vim.fn.has("win32") == 0 and it or pending
  posix_it("rejects an expansion that only looks identical after collapsing ..", function()
    vim.fn.mkdir(root .. "/other/build", "p")
    vim.fn.mkdir(root .. "/other/$B06_PROJECT", "p")
    assert(vim.uv.fs_symlink(root .. "/other/build", root .. "/alias"))
    vim.env.B06_PROJECT = "alias/../$B06_PROJECT"
    invoke(root .. "/$B06_PROJECT")
    assert.same({}, opened)
    assert.equals(6, #notices)
  end)

  it("passes literal brackets and trailing dollar signs to Telescope", function()
    vim.fn.mkdir(root .. "/[ab]", "p")
    vim.fn.mkdir(root .. "/a", "p")
    for _, name in ipairs({ "[ab]", "price$" }) do
      opened = {}
      local directory = root .. "/" .. name
      invoke(directory)
      assert.equals(6, #opened)
      for _, cwd in ipairs(opened) do
        assert.equals(directory, cwd)
      end
    end
  end)
end)
