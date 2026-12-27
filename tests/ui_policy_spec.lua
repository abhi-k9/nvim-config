local settings = require("config.settings")

local function plugin(specs, name)
  for _, spec in ipairs(specs) do
    if spec[1] == name then return spec end
  end
  error("Missing fixture plugin: " .. name)
end

describe("portable UI policies", function()
  local icons, colors
  before_each(function()
    settings.reset()
    icons = package.loaded["config.icons"]
    colors = vim.g.colors_name
  end)
  after_each(function()
    settings.reset()
    package.loaded["config.icons"] = icons
    if colors then vim.cmd.colorscheme(colors) end
  end)

  it("renders shared information and chrome without Nerd Font icons", function()
    settings.configure({ ui = { icons = false } })
    package.loaded["config.icons"] = nil
    local ascii = require("config.icons")
    assert.are.equal("E ", ascii.diagnostics.error)
    assert.are.equal("+", ascii.misc.fold)
    local ui = dofile("lua/plugins/ui.lua")
    assert.is_false(plugin(ui, "nvim-lualine/lualine.nvim").opts().options.icons_enabled)
    assert.is_false(plugin(ui, "abhi-k9/bufferline.nvim").opts().options.show_buffer_icons)
    local which_key = dofile("lua/plugins/which-key.lua")
    assert.is_false(which_key.opts.icons.mappings)
    assert.are.equal("CR ", which_key.opts.icons.keys.CR)
  end)

  it("caches Scoper status outside redraws and invalidates it on project changes", function()
    local old, cols = package.loaded.scoper, vim.o.columns
    local ok, err = pcall(function()
      vim.o.columns = 150
      settings.configure({ ui = { icons = false } })
      package.loaded["config.icons"] = nil
      local function setup()
        return plugin(dofile("lua/plugins/ui.lua"), "nvim-lualine/lualine.nvim").opts().sections.lualine_x[1]
      end
      setup()
      local component = setup()
      local label = component[1]
      package.loaded.scoper = nil
      assert.equals("", label())
      local calls = 0
      local snapshot = {
        enabled = true,
        scope = "engine",
        root = "/private",
        lsp = { selection = { path = "/private/build/Debug/compile_commands.json" } },
      }
      package.loaded.scoper = {
        status_snapshot = function()
          calls = calls + 1
          return snapshot
        end,
      }
      local function refresh(expected)
        local before = calls
        vim.api.nvim_exec_autocmds(
          "User",
          { pattern = "ScoperChanged", group = "config_build_label" }
        )
        assert.equals("", label())
        assert(vim.wait(1000, function()
          return calls > before
        end))
        for _ = 1, 25 do
          assert.equals(expected, label())
        end
        assert.equals(before + 1, calls)
      end
      refresh("scope engine  dir:Debug")
      -- A hint from the last project must not override the live selection.
      package.loaded.scoper.build_status = function()
        return { resolved = "/private/build/Debug/compile_commands.json", label = "Debug" }
      end
      snapshot.enabled = false
      if vim.fn.has("win32") == 0 then
        -- A backslash can belong to a sibling directory's literal name.
        snapshot.lsp.selection = { path = [[/private\sibling/out/compile_commands.json]] }
        refresh("DB:external")
      end
      snapshot.root = [[C:\work]]
      snapshot.lsp.selection = { path = [[C:\work\Release\compile_commands.json]] }
      refresh("dir:Release")
      snapshot.lsp.selection = { ambiguous = true }
      refresh("DB:?")
      snapshot.lsp.selection = { requested = "missing" }
      refresh("DB:!")
      snapshot.lsp.selection = { path = "/private/build/compile_commands.json" }
      refresh("DB:external")
      snapshot.lsp.selection = {}
      refresh("")
      vim.o.columns = 99
      assert.is_false(component.cond())
    end)
    package.loaded.scoper, vim.o.columns = old, cols
    assert(ok, err)
  end)

  it("uses a stock colorscheme without requiring Catppuccin highlights", function()
    settings.configure({ ui = { colorscheme = "habamax" } })
    local color = dofile("lua/plugins/colorscheme.lua")
    assert.is_false(color[1].enabled)
    assert.are.equal("habamax", vim.g.colors_name)
    local ui = dofile("lua/plugins/ui.lua")
    local bufferline = plugin(ui, "abhi-k9/bufferline.nvim")
    assert.are.same({}, bufferline.opts().highlights())
    assert.is_false(vim.tbl_contains(bufferline.dependencies, "catppuccin/nvim"))
  end)

  it("keeps image previews independent of navigation and motion", function()
    local scroll = plugin(dofile("lua/plugins/editor.lua"), "abhi-k9/neoscroll.nvim")
    assert.is_true(scroll.cond())
    local snacks = dofile("lua/plugins/images.lua")
    assert.is_true(snacks.lazy)
    assert.is_nil(snacks.event)
    assert.is_nil(snacks.opts().scroll)
    settings.configure({ mappings = { navigation = false }, images = { enabled = true } })
    assert.is_false(scroll.cond())
    assert.is_true(snacks.opts().image.enabled)
  end)

  it("disables smooth scrolling and uses static progress in reduced motion", function()
    settings.configure({ ui = { reduced_motion = true } })
    assert.is_false(plugin(dofile("lua/plugins/editor.lua"), "abhi-k9/neoscroll.nvim").cond())
    local ui = dofile("lua/plugins/ui.lua")
    local x = plugin(ui, "nvim-lualine/lualine.nvim").opts().sections.lualine_x
    local status = vim.iter(x):find(function(item)
      return item[1] == "lsp_status"
    end)
    assert.same({ "." }, status.symbols.spinner)
  end)

  it("leaves tab groups for AutoSession even after a previous native Scope setup", function()
    local previous, name = vim.g.ScopeState, vim.fn.tempname()
    require("scope").setup({ restore_state = true })
    plugin(dofile("lua/plugins/ui.lua"), "abhi-k9/scope.nvim").config()
    vim.api.nvim_exec_autocmds("SessionLoadPre", {})
    vim.g.ScopeState = vim.json.encode({ cache = { { name } } })
    vim.api.nvim_exec_autocmds("SessionLoadPost", {})
    local early = vim.fn.bufnr(name)
    vim.g.ScopeState = previous
    assert.equals(-1, early, "Scope restored the map before AutoSession's filtered hook")
  end)

  it(
    "opens the native overview from the buffer namespace without disturbing the active list",
    function()
      local scope = require("scope")
      local before = scope.snapshot()
      local source = vim.api.nvim_get_current_win()
      vim.cmd.normal(vim.g.mapleader .. "bo")
      local scratch = vim.api.nvim_get_current_buf()
      assert.equals("nofile", vim.bo[scratch].buftype)
      assert.is_false(vim.bo[scratch].buflisted)
      vim.fn.maparg("?", "n", false, true).callback()
      assert.is_truthy(vim.fn.getline(1):find("Navigate", 1, true))
      vim.fn.maparg("q", "n", false, true).callback()
      assert.equals(source, vim.api.nvim_get_current_win())
      assert.same(before, scope.snapshot())
    end
  )

  it("updates every split when an unnamed file gets a name without changing focus", function()
    local api = vim.api
    local original = api.nvim_get_current_buf()
    vim.cmd.enew()
    local buf, first = api.nvim_get_current_buf(), api.nvim_get_current_win()
    vim.cmd.vsplit()
    local second = api.nvim_get_current_win()
    local ok, err = pcall(function()
      vim.cmd.file(vim.fn.fnameescape(vim.fn.tempname()))
      assert.equals(second, api.nvim_get_current_win())
      assert.equals("%=%t %m", vim.wo[first][0].winbar)
      assert.equals(vim.wo[first][0].winbar, vim.wo[second][0].winbar)
      vim.wo[first][0].winbar = "Custom"
      vim.cmd.file(vim.fn.fnameescape(vim.fn.tempname()))
      assert.equals("Custom", vim.wo[first][0].winbar)
    end)
    api.nvim_win_close(second, true)
    api.nvim_win_set_buf(first, original)
    if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    assert.is_true(ok, tostring(err))
  end)

  it("labels file splits without claiming floats, panels or a custom winbar", function()
    local api = vim.api
    local buf = api.nvim_create_buf(true, false)
    local panel = api.nvim_create_buf(false, true)
    local path = vim.fn.tempname() .. " [100%].txt"
    api.nvim_buf_set_name(buf, path)
    vim.cmd("tabnew")
    local ok, err = pcall(function()
      api.nvim_win_set_buf(0, buf)
      local win = api.nvim_get_current_win()
      local function label()
        return vim.trim(api.nvim_eval_statusline(vim.wo[win].winbar, {
          winid = win,
          use_winbar = true,
          maxwidth = 80,
        }).str)
      end
      assert.equals(vim.fn.fnamemodify(path, ":t"), label())
      vim.cmd("vsplit")
      assert.equals(vim.wo[win].winbar, vim.wo.winbar)
      api.nvim_buf_set_lines(buf, 0, -1, false, { "draft" })
      assert.equals(vim.fn.fnamemodify(path, ":t") .. " [+]", label())
      local float = api.nvim_open_win(buf, false, {
        relative = "editor",
        row = 1,
        col = 1,
        height = 4,
        width = 20,
      })
      assert.equals("", vim.wo[float].winbar)
      api.nvim_win_close(float, true)
      -- Window-local options follow each buffer within the split.
      vim.wo[0][0].winbar = "Review controls"
      api.nvim_win_set_buf(0, panel)
      assert.equals("", vim.wo.winbar)
      api.nvim_win_set_buf(0, buf)
      assert.equals("Review controls", vim.wo.winbar)
      settings.configure({ ui = { winbar = false } })
      api.nvim_set_current_win(win)
      assert.equals("", vim.wo.winbar)
    end)
    vim.cmd("tabclose!")
    for _, b in ipairs({ panel, buf }) do
      if api.nvim_buf_is_valid(b) then api.nvim_buf_delete(b, { force = true }) end
    end
    assert.is_true(ok, tostring(err))
  end)

  it("allows global buffers without enabling the tab ownership plugin", function()
    settings.configure({ sessions = { global_buffers = true } })
    assert.is_false(plugin(dofile("lua/plugins/ui.lua"), "abhi-k9/scope.nvim").cond())
  end)

  it("starts the full config with the portable UI profile before deferred events", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local checkout = vim.fn.getcwd()
    local local_file = dir .. "/local.lua"
    vim.fn.writefile({
      'return { ui = { colorscheme = "habamax", icons = false, reduced_motion = true },',
      "sessions = { global_buffers = true, auto_restore = false, auto_save = false },",
      "tools = { servers = {}, packages = {}, parsers = {} } }",
    }, local_file)
    local script = ([=[
vim.opt.rtp:prepend(%q)
vim.g.config_local_file = %q
vim.g.treesitter_auto_install = false
vim.go.loadplugins = true
local errors = {}
vim.notify = function(message, level)
  if level == vim.log.levels.ERROR then errors[#errors + 1] = tostring(message) end
end
dofile(%q)
local installer = package.loaded["mason-tool-installer"]
if installer then installer.setup({ run_on_start = false }) end
vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
local loader = require("lazy.core.loader")
for _, name in ipairs({ "lualine.nvim", "bufferline.nvim", "which-key.nvim", "render-markdown.nvim" }) do
  loader.load(name, { cmd = "portable UI profile" })
end
vim.wait(200, function() return false end, 20)
assert(vim.g.colors_name == "habamax", "stock scheme was overwritten")
assert(not package.loaded["catppuccin"], "stock theme loaded Catppuccin")
assert(not package.loaded["scope"], "global buffers loaded scope.nvim")
assert(vim.fn.maparg("<leader>bo", "n") == "", "global buffers registered the Scope overview")
assert(not package.loaded.neoscroll, "reduced motion loaded Neoscroll")
for _, mode in ipairs({ "n", "x" }) do
  for _, key in ipairs({ "<C-d>", "<C-u>" }) do
    assert(vim.fn.maparg(key, mode):lower() == key:lower() .. "zz", "missing centered motion " .. key)
  end
end
assert(require("config.icons").diagnostics.error == "E ", "shared icons are not ASCII")
-- Drive Lualine's actual event handler and statusline without installing a server.
local clients = vim.lsp.get_clients
vim.lsp.get_clients = function(opts)
  if opts and opts.bufnr == vim.api.nvim_get_current_buf() then
    return { { id = 42, name = "fixture" } }
  end
  return clients(opts)
end
local function progress(kind, token, expected)
  vim.api.nvim_exec_autocmds("LspProgress", {
    pattern = kind,
    data = { client_id = 42, params = { token = token, value = { kind = kind } } },
  })
  local line = require("lualine").statusline(true)
  assert(line:find("fixture " .. expected, 1, true), line)
end
progress("begin", 1, ".")
progress("begin", 2, ".")
progress("end", 1, ".")
progress("end", 2, "done")
vim.lsp.get_clients = clients
-- With global buffers a file created in one tab can replace a shared target in both.
local api = vim.api
local target, first = api.nvim_get_current_buf(), api.nvim_get_current_win()
vim.cmd("tab split")
local survivor = api.nvim_create_buf(true, false)
local line = require("bufferline")
line.move(1)
api.nvim_set_current_win(first)
assert(line.get_elements({ refresh = true }).elements[1].id == survivor, "global order became tab-local")
assert(require("config.util").delete_buffer_keep_windows(target) == "deleted")
assert(api.nvim_get_current_buf() == survivor and api.nvim_win_get_buf(first) == survivor)
assert(not package.loaded.scope, "closing a global buffer loaded Scope")
assert(#errors == 0, table.concat(errors, "\n"))
io.stdout:write("portable UI profile passed\n")
]=]):format(checkout, local_file, checkout .. "/init.lua")
    vim.fn.writefile(vim.split(script, "\n", { plain = true }), dir .. "/profile.lua")
    local result = vim
      .system({ vim.v.progpath, "--headless", "--noplugin", "-u", "NONE", "-l", dir .. "/profile.lua" }, {
        text = true,
        env = {
          XDG_STATE_HOME = dir .. "/state",
          XDG_CACHE_HOME = dir .. "/cache",
          NVIM_LOG_FILE = dir .. "/nvim.log",
        },
      })
      :wait(15000)
    vim.fn.delete(dir, "rf")
    assert.are.equal(0, result.signal, (result.stderr or "") .. (result.stdout or ""))
    assert.are.equal(0, result.code, (result.stderr or "") .. (result.stdout or ""))
    assert.is_truthy((result.stdout or ""):find("portable UI profile passed", 1, true))
  end)
end)
