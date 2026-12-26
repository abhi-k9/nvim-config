-- Start a real editor. The test runner normally prepends the config itself,
-- which would bypass the first runtimepath lookup in init.lua.
local function launch(root, checkout, profile, mode)
  local args = { vim.v.progpath, "-u", checkout .. "/init.lua" }
  if mode == "launcher" or mode == "no_links" then
    local script = checkout .. "/scripts/nvim-profile.py"
    vim.fn.mkdir(checkout .. "/scripts", "p")
    assert(vim.uv.fs_copyfile("scripts/nvim-profile.py", script))
    args = { vim.fn.has("win32") == 1 and "python" or "python3", script }
    if mode == "no_links" then table.insert(args, "--no-links") end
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

  it("loads a literal comma and Ex punctuation without creating profile links", function()
    local profile = root .. "/project, α #50%"
    assert(vim.uv.fs_rename(vim.fs.dirname(checkout), profile))
    launch(root, profile .. "/nvim", profile, "no_links")
    assert.is_nil(vim.uv.fs_lstat(root .. "/aliases"))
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
  it("skips structural motions without a parser and retries after a filetype change", function()
    local lines = { "-- first", "local function a() end", "local function b() end" }
    vim.cmd.enew()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
    vim.bo.filetype = "test_missing_parser"
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    assert.is_nil((vim.treesitter.get_parser(0)))
    for _, keys in ipairs({ "]f", "[f", "]k", "[k", "]a", "[a", "d]f" }) do
      vim.cmd.normal(keys)
      assert.same({ 1, 0 }, vim.api.nvim_win_get_cursor(0), keys)
      assert.same(lines, vim.api.nvim_buf_get_lines(0, 0, -1, false), keys)
    end
    vim.cmd.normal("v]f")
    assert.equals("v", vim.fn.mode())
    assert.same({ 1, 0 }, vim.api.nvim_win_get_cursor(0))
    vim.cmd("normal! " .. string.char(27))

    -- The bundled Lua parser is available even in an offline Core profile.
    vim.bo.filetype = "lua"
    vim.cmd.normal("2]f")
    assert.equals(3, vim.fn.line("."))
    vim.cmd.normal("[f")
    assert.equals(2, vim.fn.line("."))
    vim.api.nvim_buf_delete(0, { force = true })
  end)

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

  it("keeps checkout specs and the first parser visible after a cold install", function()
    local result = vim
      .system({
        vim.v.progpath,
        "--headless",
        "--noplugin",
        "-u",
        "NONE",
        "-i",
        "NONE",
        "-l",
        "tests/fixtures/cold_install.lua",
      }, { text = true })
      :wait(10000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, result.stderr)
    assert.is_truthy(result.stdout:find("first parser survived cold reset", 1, true), result.stderr)
  end)
end)
