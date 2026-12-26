-- A separate process exercises startup before the test runner loads Lazy.
-- Keep the real plugin cache but use disposable paths for everything else.
describe("offline startup", function()
  local function run(body, empty)
    local path = vim.fn.tempname()
    local config = vim.fn.stdpath("config")
    local env = {
      NVIM_OFFLINE = "1",
      XDG_CONFIG_HOME = vim.fs.dirname(config),
      XDG_STATE_HOME = path .. "/state",
      XDG_CACHE_HOME = path .. "/cache",
    }
    if empty then env.XDG_DATA_HOME = path .. "/data" end
    local result = vim
      .system({ vim.v.progpath, "--headless", "-i", "NONE", "-u", "NONE", "-l", "-" }, {
        env = env,
        text = true,
        stdin = [[
        vim.go.loadplugins = true
        vim.g.config_local_file = false
        dofile(vim.fn.stdpath("config") .. "/init.lua")
      ]] .. body,
      })
      :wait(15000)
    vim.fn.delete(path, "rf")
    assert.equals(0, result.signal, (result.stderr or "") .. (result.stdout or ""))
    assert.equals(0, result.code, (result.stderr or "") .. (result.stdout or ""))
  end

  it("keeps help available without attempting the first clone", function()
    run(
      [[
      assert(vim.g.nvim_offline)
      assert(not package.loaded.lazy)
      assert(not vim.uv.fs_stat(vim.fn.stdpath("data") .. "/lazy"))
      vim.cmd("ConfigHelp offline")
      assert(vim.api.nvim_get_current_line() == "## 2. Install (on the offline machine)")
    ]],
      true
    )
  end)

  it("turns off provisioning without losing install requirements or activation", function()
    run([[
      local options = require("lazy.core.config").options
      assert(not options.install.missing and not options.checker.enabled)
      require("lazy").load({ plugins = { "neo-tree.nvim" } })
      assert(require("neo-tree.sources.filesystem.lib.filter_external").begin)
      assert(require("neo-tree.sources.common.preview_content").read)
      assert(not require("mason.settings").current.registry_cache.refresh)
      assert(not require("mason-tool-installer.config").current.run_on_start)
      local intent = require("config.tool_intent")
      local declared = intent.resolved()
      assert(intent.parsers_requested(declared.parsers))
      assert(not intent.parser_provisioning(declared.parsers))
      assert(vim.tbl_contains(declared.servers, "clangd"))
      assert(vim.tbl_contains(declared.servers, "tombi"))
      assert(not vim.tbl_contains(declared.servers, "taplo"))
      assert(not vim.tbl_contains(declared.packages, "tombi"))
      assert(not vim.tbl_contains(declared.packages, "taplo"))
      assert(vim.tbl_contains(declared.packages, "stylua"))
      local registry = require("mason-registry")
      registry.update = function() error("registry update in offline mode") end
      require("lazy").load({ plugins = { "mason-lspconfig.nvim", "blink.cmp" } })
      local bridge = require("mason-lspconfig.settings").current
      assert(#bridge.ensure_installed == 0 and bridge.automatic_enable ~= false)
      assert(vim.deep_equal(declared, intent.resolved()))
      assert(vim.tbl_contains(bridge.automatic_enable.exclude, "taplo"))
      assert(vim.lsp.config.tombi.cmd_env.TOMBI_OFFLINE == "true")
      local root = vim.fs.normalize(vim.fn.tempname())
      vim.fn.mkdir(root .. "/nested/src", "p")
      vim.fn.writefile({}, root .. "/tombi.toml")
      vim.fn.mkdir(root .. "/nested/.config", "p")
      local path = root .. "/nested/src/example.toml"
      vim.fn.writefile({}, path)
      local buf = vim.fn.bufadd(path)
      local server = vim.lsp.config.tombi
      for _, marker in ipairs({ ".tombi.toml", ".config/tombi.toml" }) do
        local file = root .. "/nested/" .. marker
        vim.fn.writefile({}, file)
        local project
        if server.root_dir then
          server.root_dir(buf, function(dir) project = dir end)
        else
          project = vim.fs.root(buf, server.root_markers)
        end
        assert(project == root .. "/nested", marker .. " resolved to " .. tostring(project))
        vim.fn.delete(file)
      end
      vim.fn.delete(root, "rf")
      local fuzzy = require("blink.cmp.config").fuzzy
      assert(fuzzy.implementation == "lua" or fuzzy.prebuilt_binaries.download == false)
    ]])
  end)
end)
