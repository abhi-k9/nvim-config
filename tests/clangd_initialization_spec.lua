local settings = require("config.settings")
local scoper = require("scoper")

describe("clangd initialization", function()
  local request, id
  local original = vim.env.CLANGD_FLAGS

  before_each(function()
    vim.env.CLANGD_FLAGS = nil
    settings.reset()
    require("lazy").load({ plugins = { "nvim-lspconfig" } })
    require("scoper.lsp").dispose()
    vim.lsp.config.clangd = {}
    request = vim.fn.tempname()
  end)

  after_each(function()
    local client = id and vim.lsp.get_client_by_id(id)
    if client then client:stop(true) end
    vim.fn.delete(request)
    settings.reset()
    vim.env.CLANGD_FLAGS = original
  end)

  local function configure(server, lsp)
    settings.configure({ lsp = { servers = { clangd = server } } })
    scoper.setup({ lsp = lsp or { mode = "filtered" } })
    dofile("lua/plugins/lsp.lua")[1].config()
    return require("scoper.lsp").status().effective or vim.lsp.config.clangd.cmd
  end

  for _, encoding in ipairs({ "utf-8", "utf-16" }) do
    it("negotiates " .. encoding .. " without the legacy extension on the wire", function()
      local general = encoding == "utf-16" and { positionEncodings = { encoding } } or nil
      configure({ capabilities = { general = general } })
      local config = vim.deepcopy(vim.lsp.config.clangd)
      config.root_dir = vim.fn.getcwd()
      config.cmd = {
        vim.v.progpath,
        "-u",
        "NONE",
        "-i",
        "NONE",
        "-l",
        "tests/fixtures/lsp_initialize.lua",
        request,
        encoding,
      }
      id = assert(vim.lsp.start(config))
      local client = assert(vim.lsp.get_client_by_id(id))
      assert.is_true(vim.wait(5000, function()
        return client.initialized
      end))
      local caps = vim.json.decode(vim.fn.readfile(request)[1]).params.capabilities
      assert.is_nil(caps.offsetEncoding)
      assert.same(general or vim.lsp.protocol.make_client_capabilities().general, caps.general)
      assert.is_true(caps.textDocument.completion.editsNearCursor)
      assert.is_true(caps.textDocument.completion.completionItem.snippetSupport)
      assert.equals(encoding, client.offset_encoding)
      client:stop()
      assert.is_true(vim.wait(3000, function()
        return not vim.lsp.get_client_by_id(id)
      end))
    end)
  end
end)
