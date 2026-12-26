-- Start a real editor. The test runner normally prepends the config itself,
-- which would bypass the first runtimepath lookup in init.lua.
local function launch(root, checkout, profile, mode)
  local args = { vim.v.progpath, "-u", checkout .. "/init.lua" }
  if mode == "launcher" then
    local script = checkout .. "/scripts/nvim-profile.py"
    vim.fn.mkdir(checkout .. "/scripts", "p")
    assert(vim.uv.fs_copyfile("scripts/nvim-profile.py", script))
    args = { vim.fn.has("win32") == 1 and "python" or "python3", script }
  end
  vim.list_extend(args, {
    "--headless",
    "-i",
    "NONE",
    "--cmd",
    mode == "direct" and "unlet! $literal" or "let $literal = 'sibling'",
    "-c",
    "lua dofile(vim.env.RUNTIME_PROBE)",
    "-c",
    "qa!",
  })
  local result = vim
    .system(args, {
      text = true,
      env = {
        NVIM_PROFILE_DIR = root .. "/aliases",
        RUNTIME_PROBE = vim.fs.abspath("tests/fixtures/runtime_probe.lua"),
        EXPECTED_CHECKOUT = checkout,
        NVIM_OFFLINE = "1",
        GIT_ALLOW_PROTOCOL = "file",
        XDG_CONFIG_HOME = profile,
        XDG_STATE_HOME = root .. "/state",
        XDG_CACHE_HOME = root .. "/cache",
      },
    })
    :wait(20000)
  assert.equals(0, result.code, result.stderr)
  assert.is_truthy(result.stdout:find("literal checkout verified", 1, true), result.stderr)
end

describe("configuration runtime path during cold installation", function()
  local root, checkout
  before_each(function()
    root = vim.fn.tempname()
    checkout = root .. "/work [ab], α #% $literal/nvim"
    -- Reuse only the verified plugins and the runner's isolated config.
    for file, kind in vim.fs.dir(vim.env.NVIM_TEST_CONFIG, { depth = math.huge }) do
      if kind == "file" then
        local target = checkout .. "/" .. file
        vim.fn.mkdir(vim.fs.dirname(target), "p")
        assert(vim.uv.fs_copyfile(vim.env.NVIM_TEST_CONFIG .. "/" .. file, target))
      end
    end
  end)
  after_each(function()
    vim.fn.delete(root, "rf")
  end)

  it("loads the requested -u checkout even when its brackets match a sibling", function()
    local sibling = checkout:gsub("%[ab%]", "a")
    vim.fn.mkdir(sibling .. "/lua/config", "p")
    vim.fn.writefile({ "error('wrong checkout')" }, sibling .. "/lua/config/settings.lua")
    launch(root, checkout, root .. "/empty", "direct")
  end)

  it("launches the full profile before Neovim can expand its path", function()
    launch(root, checkout, root .. "/empty", "launcher")
  end)

  it("preserves a plain profile link for native runtime searches", function()
    -- Simulate a defined $literal in the physical path. The link is the
    -- only safe spelling for both the Lua loader and :runtime.
    local profile = root .. "/plain"
    local windows = vim.fn.has("win32") == 1
    assert(vim.uv.fs_symlink(vim.fs.dirname(checkout), profile, { dir = true, junction = windows }))
    launch(root, profile .. "/nvim", profile, "link")
  end)
end)

describe("runtime path after Lazy setup", function()
  it("keeps Vimscript editing safe before parser builds and enables matching queries", function()
    require("lazy").load({ plugins = { "nvim-treesitter-context" } })
    local lines = { "let g:x = 0", "function! Sample(x) abort", "  return a:x", "endfunction" }
    vim.cmd.enew()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
    vim.bo.filetype = "vim"
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    assert.is_truthy(vim.treesitter.query.get("vim", "highlights"))
    assert.is_truthy(vim.treesitter.query.get("vim", "folds"))
    vim.cmd.normal("]f")
    -- Identify the older grammar independently of the plugin queries. A
    -- broken query with a compatible parser must still fail this test.
    if pcall(vim.treesitter.query.parse, "vim", "(elseif_statement)") then
      assert.equals(1, vim.fn.line("."))
      vim.cmd.normal("daf")
      vim.cmd.normal(vim.g.mapleader .. "cC")
      assert.same(lines, vim.api.nvim_buf_get_lines(0, 0, -1, false))
      assert.is_truthy(vim.fn.execute("messages"):find(":TSInstall! vim", 1, true))
    else
      assert.is_truthy(vim.treesitter.query.get("vim", "context"))
      assert.is_truthy(vim.treesitter.query.get("vim", "textobjects"))
      assert.equals(2, vim.fn.line("."))
    end
    vim.api.nvim_buf_delete(0, { force = true })
  end)

  it("keeps checkout specs visible after lazy resets its discovery cache", function()
    local dir = vim.fn.tempname()
    local checkout = dir .. "/checkout"
    local manager = vim.fs.dirname(
      vim.fs.dirname(vim.fs.dirname(debug.getinfo(require("lazy").setup, "S").source:sub(2)))
    )
    vim.fn.mkdir(checkout .. "/lua/config", "p")
    vim.fn.mkdir(checkout .. "/lua/plugins", "p")
    vim.fn.writefile(vim.fn.readfile("lua/config/lazy.lua"), checkout .. "/lua/config/lazy.lua")
    local helper = "/lua/config/runtime_path.lua"
    assert(vim.uv.fs_copyfile("." .. helper, checkout .. helper))
    vim.fn.writefile(
      vim.fn.readfile("lua/config/settings.lua"),
      checkout .. "/lua/config/settings.lua"
    )
    vim.fn.writefile(
      { 'return { { "audit/cold-fixture" } }' },
      checkout .. "/lua/plugins/probe.lua"
    )
    local script = ([=[
vim.opt.rtp:prepend(%q)
vim.opt.rtp:append(%q)
require('lazy')
local marker = vim.fn.stdpath('data') .. '/lazy/lazy.nvim/lua/lazy'
vim.fn.mkdir(marker, 'p')
vim.fn.writefile({ '-- already loaded manager' }, marker .. '/init.lua')
local installs = 0
package.preload['lazy.manage'] = function()
  return { install = function()
    installs = installs + 1
    -- Real plugin build hooks require new modules while installation is
    -- running, refreshing lazy's runtime discovery after its rtp reset.
    pcall(require, 'cold_install_uncached_module')
    vim.fn.mkdir(vim.fn.stdpath('data') .. '/lazy/cold-fixture', 'p')
  end }
end
vim.go.loadplugins = true
dofile(%q)
assert(installs == 1, 'fixture did not force a cold installation round')
assert(require('lazy.core.config').plugins['cold-fixture'], 'spec lost after cold install reset')
local site = vim.fn.stdpath('data') .. '/site'
assert(vim.fn.mkdir(site .. '/parser', 'p') == 1)
vim.fn.writefile({}, site .. '/parser/discovery-fixture')
assert(#vim.api.nvim_get_runtime_file('parser/discovery-fixture', false) == 1,
  'first-start parser installation directory dropped from runtimepath')
io.stdout:write('checkout specs survived cold reset\n')
]=]):format(checkout, manager, checkout .. "/lua/config/lazy.lua")
    vim.fn.writefile(vim.split(script, "\n", { plain = true }), dir .. "/run.lua")
    local result = vim
      .system({ vim.v.progpath, "--headless", "-u", "NONE", "-l", dir .. "/run.lua" }, {
        text = true,
        env = {
          XDG_CONFIG_HOME = dir .. "/unrelated-config",
          XDG_DATA_HOME = dir .. "/data",
          XDG_STATE_HOME = dir .. "/state",
          XDG_CACHE_HOME = dir .. "/cache",
          NVIM_APPNAME = "nvim",
          NVIM_LOG_FILE = dir .. "/nvim.log",
        },
      })
      :wait(10000)
    vim.fn.delete(dir, "rf")
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, result.stderr)
    assert.is_truthy(result.stdout:find("checkout specs survived cold reset", 1, true))
  end)
end)
