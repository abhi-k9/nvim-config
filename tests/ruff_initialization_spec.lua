local settings = require("config.settings")

describe("Ruff initialization on the wire", function()
  local request, command, id

  before_each(function()
    settings.reset()
    request = vim.fn.tempname()
    command = {
      vim.v.progpath,
      "-u",
      "NONE",
      "-i",
      "NONE",
      "-l",
      "tests/fixtures/lsp_initialize.lua",
      request,
    }
    require("lazy").load({ plugins = { "nvim-lspconfig" } })
    vim.lsp.config.ruff = {}
  end)

  after_each(function()
    local client = id and vim.lsp.get_client_by_id(id)
    if client then client:stop(true) end
    vim.fn.delete(request)
    settings.reset()
  end)

  local function initialize(expected_cmd)
    dofile("lua/plugins/lsp.lua")[1].config()
    -- Replace only the transport after Neovim merges the runtime and user configs.
    local config = vim.deepcopy(vim.lsp.config.ruff)
    assert.same(expected_cmd or { "ruff", "server" }, config.cmd)
    config.cmd = command
    config.root_dir = vim.fn.getcwd()
    id = assert(vim.lsp.start(config))
    assert.is_true(vim.wait(5000, function()
      local client = vim.lsp.get_client_by_id(id)
      return client and client.initialized
    end))
    vim.lsp.get_client_by_id(id):stop()
    assert.is_true(vim.wait(3000, function()
      return not vim.lsp.get_client_by_id(id)
    end))
    local data = vim.json.decode(vim.fn.readfile(request)[1])
    assert.equals("initialize", data.method)
    vim.fn.delete(request)
    return data.params.initializationOptions
  end

  it("omits unused options on first start and restart", function()
    assert.is_nil(initialize())
    assert.is_nil(initialize())
  end)

  it("excludes disabled Ruff from installation and automatic activation", function()
    settings.configure({ lsp = { servers = { ruff = false } } })
    local bridge = require("config.tooling").configure_servers({ ensure_installed = { "ruff" } })
    assert.same({}, bridge.ensure_installed)
    assert.is_true(vim.tbl_contains(bridge.automatic_enable.exclude, "ruff"))
  end)

  it("keeps user settings, including false, lists and project overrides", function()
    local options = { organizeImports = false, lineLength = 80, lint = { select = { "E", "F" } } }
    local ruff = { cmd = command, init_options = { settings = options } }
    settings.configure({ lsp = { servers = { ruff = ruff } } })
    settings.for_project(vim.fn.getcwd(), {
      lsp = { servers = { ruff = { init_options = { settings = { lineLength = 100 } } } } },
    })
    local expected =
      { settings = { organizeImports = false, lineLength = 100, lint = { select = { "E", "F" } } } }
    assert.same(expected, initialize(command))
    assert.same(expected, initialize(command))
    assert.equals(80, options.lineLength)
  end)
end)
