describe("finder mapping project roots", function()
  local root, old_variable, old_notify, notices, opened
  local old_backend = {}
  local Settings = require("config.settings")
  local backends = {
    { module = "telescope.builtin", spec = 1, keys = { "<leader>ff", "<leader>fg", "<leader>fw" } },
    { module = "fzf-lua", spec = 2, keys = { "<leader>Ff", "<leader>Fg", "<leader>Fw" } },
  }

  before_each(function()
    root = vim.fs.normalize(vim.fn.tempname(), { expand_env = false })
    for _, name in ipairs({ "$B06_PROJECT", "other", "price$" }) do
      vim.fn.mkdir(root .. "/" .. name, "p")
    end
    old_variable, vim.env.B06_PROJECT = vim.env.B06_PROJECT, "other"
    old_notify, notices, opened = vim.notify, {}, {}
    vim.notify = function(message)
      table.insert(notices, message)
    end
    for _, backend in ipairs(backends) do
      old_backend[backend.module] = package.loaded[backend.module]
      package.loaded[backend.module] = setmetatable({}, {
        __index = function()
          return function(opts)
            table.insert(opened, opts.cwd)
          end
        end,
      })
    end
  end)

  after_each(function()
    for _, backend in ipairs(backends) do
      package.loaded[backend.module] = old_backend[backend.module]
    end
    vim.notify, vim.env.B06_PROJECT = old_notify, old_variable
    Settings.reset()
    vim.fn.delete(root, "rf")
  end)

  local function invoke(backend, directory)
    Settings.configure({ search = { root = directory } })
    for _, key in ipairs(require("plugins.finder")[backend.spec].keys) do
      if vim.tbl_contains(backend.keys, key[1]) then key[2]() end
    end
  end

  local posix_it = vim.fn.has("win32") == 0 and it or pending
  posix_it(
    "refuses a POSIX fzf root whose bracket expression matches a sibling directory",
    function()
      vim.fn.mkdir(root .. "/[ab]", "p")
      vim.fn.mkdir(root .. "/a", "p")
      invoke(backends[2], root .. "/[ab]")
      assert.same({}, opened)
      assert.equals(3, #notices)
      assert.is_truthy(notices[1]:find("[ab]", 1, true))
    end
  )

  for _, backend in ipairs(backends) do
    it("keeps " .. backend.module .. " from searching an expanded sibling", function()
      invoke(backend, root .. "/$B06_PROJECT")
      assert.same({}, opened)
      assert.equals(3, #notices)
      assert.is_truthy(notices[1]:find("$B06_PROJECT", 1, true))
    end)

    it("preserves a literal trailing dollar with " .. backend.module, function()
      local directory = root .. "/price$"
      invoke(backend, directory)
      assert.same({ directory, directory, directory }, opened)
    end)
  end
end)
