-- Only the explorer uses this partial Scoper double. Broadcasting to
-- the real clangd listener would run project work against a fake API.
local function scope_changed()
  vim.api.nvim_exec_autocmds(
    "User",
    { pattern = "ScoperChanged", group = "config_scoper_explorer" }
  )
end

-- Capture just the debounce registered by this isolated User event.
-- Run its actual callback even if setup cancels the timer first.
local function pending_change()
  local defer, callback, timer = vim.defer_fn
  vim.defer_fn = function(fn, ms)
    callback, timer = fn, defer(fn, ms)
    return timer
  end
  local ok, err = pcall(scope_changed)
  vim.defer_fn = defer
  assert.is_true(ok, err)
  assert.is_function(callback)
  return function()
    if not timer:is_closing() then timer:close() end
    callback()
  end
end

describe("optional Scoper explorer decoration", function()
  local Adapter, scoper, manager, opts, enabled, captures, redraws, original, root, decorations
  local previous_adapter, previous_renderer, renderer, refreshes
  local function node(kind, path, depth)
    return {
      type = kind,
      get_id = function()
        return path
      end,
      get_depth = function()
        return depth or 2
      end,
    }
  end
  local function render(kind, path, tree, depth)
    return opts.filesystem.components.name({}, node(kind, path, depth), { path = tree or root })
  end
  before_each(function()
    previous_adapter = package.loaded["config.scoper_explorer"]
    package.loaded["config.scoper_explorer"] = nil
    Adapter = require("config.scoper_explorer")
    scoper, manager = package.loaded.scoper, package.loaded["neo-tree.sources.manager"]
    previous_renderer = package.loaded["neo-tree.ui.renderer"]
    renderer = {
      show_nodes = function(items)
        return items
      end,
    }
    package.loaded["neo-tree.ui.renderer"] = renderer
    refreshes = 0
    root = vim.fs.normalize(vim.fn.getcwd())
    enabled, captures, redraws = true, 0, 0
    decorations = { text = "name", highlight = "GitColour", extra = "kept" }
    original = function()
      return decorations
    end
    opts = { filesystem = { components = { name = original } } }
    package.loaded.scoper = {
      snapshot = function()
        return { enabled = enabled, root = root, scope = "cpp" }
      end,
      matcher = function()
        captures = captures + 1
        return function(path)
          return path:match("%.cpp$") ~= nil
        end
      end,
    }
    package.loaded["neo-tree.sources.manager"] = {
      refresh = function(source)
        assert.equals("filesystem", source)
        refreshes = refreshes + 1
      end,
      redraw = function(source)
        assert.equals("filesystem", source)
        redraws = redraws + 1
      end,
    }
    Adapter.setup(opts, { enabled = true, debounce_ms = 1 })
  end)
  after_each(function()
    Adapter.setup(opts, false)
    package.loaded["config.scoper_explorer"] = previous_adapter
    package.loaded["neo-tree.ui.renderer"] = previous_renderer
    package.loaded.scoper, package.loaded["neo-tree.sources.manager"] = scoper, manager
  end)

  it("shares file decisions across redraws and expires them on ScoperChanged", function()
    local calls, accepted = 0, false
    package.loaded.scoper.matcher = function()
      return function()
        calls = calls + 1
        return accepted
      end
    end
    local file = root .. "/example.cpp"
    assert.equals("- name", render("file", file).text)
    assert.equals("- name", render("file", file).text)
    assert.equals(1, calls)
    accepted = true
    scope_changed()
    assert.equals("name", render("file", file).text)
    assert.equals(2, calls)
  end)

  it("dims and marks only out-of-scope files without changing base components", function()
    local result = render("file", root .. "/main.h")
    assert.equals("- name", result.text)
    assert.equals("NeoTreeDimText", result.highlight)
    assert.equals("kept", result.extra)
    assert.equals("name", decorations.text)
    assert.equals(decorations, render("file", root .. "/main.cpp"))
    assert.equals(decorations, render("directory", root .. "/src"))
    assert.equals(1, captures)
    assert.equals("name [scope: cpp]", render("directory", root, root, 1).text)
  end)

  it("marks only directories proven excluded by the optional public predicate", function()
    package.loaded.scoper.excluded_directory_matcher = function()
      return function(path)
        return path == root .. "/vendor"
      end
    end
    assert.equals("- name", render("directory", root .. "/vendor").text)
    assert.equals(decorations, render("directory", root .. "/src"))
  end)

  it("keeps scope labels and exclusion markers together on a rerooted directory", function()
    package.loaded.scoper.excluded_directory_matcher = function()
      return function(path)
        return path == root .. "/vendor"
      end
    end
    local result = render("directory", root .. "/vendor", root .. "/vendor", 1)
    assert.equals("- name [scope: cpp]", result.text)
    assert.equals("NeoTreeDimText", result.highlight)
  end)

  it("reconfigures defaults until an explicit runtime toggle takes ownership", function()
    Adapter.configure(opts, false)
    assert.equals(decorations, render("file", root .. "/a.h"))
    Adapter.configure(opts, true)
    assert.equals("- name", render("file", root .. "/a.h").text)
    Adapter.toggle()
    Adapter.configure(opts, true)
    assert.equals(decorations, render("file", root .. "/a.h"))
  end)

  it("does not redraw disabled markers when a pending scope update arrives", function()
    Adapter.configure(opts, true)
    local deliver = pending_change()
    Adapter.toggle()
    local count = redraws
    deliver()
    assert.equals(count, redraws)
  end)

  it("leaves unrelated roots alone, including matching path prefixes", function()
    assert.equals(decorations, render("file", root .. "-other/main.h", root .. "-other"))
    assert.equals("- name", render("file", root .. "/src/main.h", root .. "/src").text)
  end)

  it("invalidates disabled scope state and coalesces redraws", function()
    render("file", root .. "/main.h")
    enabled = false
    for _ = 1, 3 do
      scope_changed()
    end
    assert.equals(decorations, render("file", root .. "/main.h"))
    assert.is_true(vim.wait(1000, function()
      return redraws == 1
    end))
    assert.equals(1, captures)
  end)

  it("does nothing when Scoper or its supported APIs are missing", function()
    for _, replacement in ipairs({
      false,
      {},
      {
        snapshot = function()
          error("unavailable")
        end,
        matcher = function()
          error("unavailable")
        end,
      },
    }) do
      package.loaded.scoper = replacement
      assert.equals(decorations, render("file", root .. "/main.h"))
    end
  end)

  it("does not load a missing explorer manager during scope changes", function()
    package.loaded["neo-tree.sources.manager"] = nil
    local deliver = pending_change()
    deliver()
    assert.is_nil(package.loaded["neo-tree.sources.manager"])
    assert.equals(0, redraws)
  end)

  it("compares Windows roots with normalized separators and case", function()
    local has = vim.fn.has
    vim.fn.has = function(feature)
      return feature == "win32" and 1 or has(feature)
    end
    root = [[C:\Work\Project]]
    local ok, err = pcall(function()
      assert.equals("- name", render("file", "c:/work/project/src/a.h", "c:/work/project/src").text)
      assert.equals(decorations, render("file", "c:/work/project2/a.h", "c:/work/project2"))
    end)
    vim.fn.has = has
    assert.is_true(ok, err)
  end)

  it("does not interpret literal root characters as environment variables", function()
    local value = vim.env.NVIM_SCOPER_MARKER_TEST
    vim.env.NVIM_SCOPER_MARKER_TEST = "expanded"
    root = root .. "/$NVIM_SCOPER_MARKER_TEST"
    local ok, err = pcall(function()
      local other = root:gsub("%$NVIM_SCOPER_MARKER_TEST", "expanded")
      assert.equals(decorations, render("file", other .. "/a.h", other))
      assert.equals("- name", render("file", root .. "/a.h").text)
    end)
    vim.env.NVIM_SCOPER_MARKER_TEST = value
    assert.is_true(ok, err)
  end)

  it("supports custom or absent markers without overriding normal colours", function()
    Adapter.setup(opts, { enabled = true, marker = "", dim = false, show_scope = false })
    assert.same(decorations, render("file", root .. "/main.h"))
    assert.equals(decorations, render("directory", root, root, 1))
    Adapter.setup(opts, { enabled = true, marker = "out", highlight = "Comment" })
    local result = render("file", root .. "/main.h")
    assert.equals("out name", result.text)
    assert.equals("Comment", result.highlight)
  end)

  it("removes wrappers and pending redraws when disabled or reconfigured", function()
    Adapter.setup(opts, true)
    assert.equals("- name", render("file", root .. "/main.h").text)
    local deliver = pending_change()
    Adapter.setup(opts, false)
    assert.equals(original, opts.filesystem.components.name)
    deliver()
    assert.equals(0, redraws)
  end)
  local function items()
    return {
      {
        type = "directory",
        path = root,
        children = {
          { type = "file", path = root .. "/main.cpp" },
          { type = "file", path = root .. "/main.h" },
          { type = "directory", path = root .. "/src" },
          { type = "directory", path = root .. "/vendor" },
        },
      },
    }
  end
  local function filtered(source, path, entries)
    return renderer.show_nodes(
      entries or items(),
      { name = source or "filesystem", path = path or root }
    )
  end

  it("leaves trees reached through unrelated or missing parents untouched", function()
    if vim.fn.has("win32") == 1 then
      pending("requires POSIX symlink traversal before ..")
      return
    end
    local tmp = vim.fn.tempname()
    vim.fn.mkdir(tmp .. "/project/src", "p")
    vim.fn.mkdir(tmp .. "/other/build", "p")
    vim.fn.mkdir(tmp .. "/other/src", "p")
    local ok, err = pcall(function()
      root = assert(vim.uv.fs_realpath(tmp .. "/project"))
      assert(vim.uv.fs_symlink(tmp .. "/other/build", root .. "/alias"))
      Adapter.configure(opts, true, true)
      for _, parent in ipairs({ "alias", "missing" }) do
        local tree = root .. "/" .. parent .. "/../src"
        local file = tree .. "/main.h"
        local rows = { { type = "file", path = file } }
        assert.same(rows, filtered(nil, tree, rows))
        assert.equals(decorations, render("file", file, tree))
      end
      -- A real parent inside the project should still select the active scope.
      local tree = root .. "/src/.."
      assert.equals("- name", render("file", root .. "/main.h", tree).text)
    end)
    vim.fn.delete(tmp, "rf")
    assert(ok, err)
  end)

  it("admits new files after capacity without churning a larger repeated scan", function()
    local calls = 0
    package.loaded.scoper.matcher = function()
      return function(path)
        calls = calls + 1
        return path:match("%.cpp$") ~= nil
      end
    end
    Adapter.configure(opts, true, true)
    local rows = {}
    for i = 1, 8192 do
      rows[i] = { type = "file", path = root .. "/a/" .. i .. ".cpp" }
    end
    local entries = {
      { type = "directory", path = root .. "/a", children = rows },
      { type = "file", path = root .. "/overflow.h" },
    }
    for _ = 1, 2 do
      local result = filtered(nil, nil, entries)
      assert.equals(1, #result)
      assert.equals(8192, #result[1].children)
    end
    assert.equals(8194, calls)
    local later = {
      { type = "file", path = root .. "/b/shown.cpp" },
      { type = "file", path = root .. "/b/hidden.h" },
    }
    for _ = 1, 2 do
      assert.same({ later[1] }, filtered(nil, root .. "/b", later))
      assert.equals("- name", render("file", later[2].path).text)
    end
    assert.equals(8196, calls)
    -- Eviction must release old keys, even while the same scope stays active.
    render("file", rows[1].path)
    assert.equals(8197, calls)
    scope_changed()
    filtered(nil, root .. "/b", later)
    assert.equals(8199, calls)
  end)

  it("keeps repeated large scans warm when markers also visit the overflow", function()
    local calls = 0
    package.loaded.scoper.matcher = function()
      return function()
        calls = calls + 1
        return true
      end
    end
    Adapter.configure(opts, true, true)
    local rows = {}
    for i = 1, 8193 do
      rows[i] = { type = "file", path = root .. "/" .. i }
    end
    filtered(nil, nil, rows)
    render("file", rows[8193].path)
    calls = 0
    filtered(nil, nil, rows)
    assert.equals(1, calls)
  end)

  it("drops a stale root label when checking a directory changes the scope", function()
    package.loaded.scoper.excluded_directory_matcher = function()
      return function()
        scope_changed()
        return true
      end
    end
    assert.equals(decorations, render("directory", root, root, 1))
  end)

  it("discards a filtered scan or marker invalidated inside a file predicate", function()
    package.loaded.scoper.matcher = function()
      return function()
        scope_changed()
        return false
      end
    end
    Adapter.configure(opts, true, true)
    assert.same(items(), filtered())
    assert.same(decorations, render("file", root .. "/changed.h"))
  end)

  for _, step in ipairs({ "snapshot", "matcher", "excluded_directory_matcher" }) do
    it("discards a capture invalidated inside " .. step, function()
      local api = package.loaded.scoper
      local original_provider = api[step]
      api[step] = function()
        api[step] = original_provider
        scope_changed()
        if step == "snapshot" then return { enabled = false } end
        return function()
          return false
        end
      end
      Adapter.configure(opts, false, true)
      assert.same(items(), filtered())
      assert.equals(3, #filtered()[1].children)
    end)
  end

  it("skips normalization for clear descendants and protects equivalent tree roots", function()
    local calls = {}
    package.loaded.scoper.excluded_directory_matcher = function()
      return function(path)
        calls[#calls + 1] = path
        return true
      end
    end
    Adapter.configure(opts, false, true)
    local rows = {}
    for _, suffix in ipairs({ "", "/.", "/a/..", "/src", "/.vendor", "/a/b" }) do
      rows[#rows + 1] = { type = "directory", path = root .. suffix }
    end
    filtered(nil, nil, {})
    local normalize, count = vim.fs.normalize, 0
    vim.fs.normalize = function(...)
      count = count + 1
      return normalize(...)
    end
    local ok, result = pcall(filtered, nil, nil, rows)
    vim.fs.normalize = normalize
    assert(ok, result)
    assert.same({ rows[1], rows[2], rows[3] }, result)
    assert.same({ rows[4].path, rows[5].path, rows[6].path }, calls)
    assert.is_true(count <= 2)
  end)

  it("keeps directories when the exclusion predicate gives no definite answer", function()
    package.loaded.scoper.excluded_directory_matcher = function()
      return function()
        return vim.NIL
      end
    end
    Adapter.configure(opts, true, true)
    local rows = { { type = "directory", path = root .. "/src" } }
    assert.same(rows, filtered(nil, nil, rows))
    assert.equals(decorations, render("directory", rows[1].path))
  end)

  it("filters files and definite subtrees without mutating scan items", function()
    package.loaded.scoper.excluded_directory_matcher = function()
      return function(path)
        return path == root .. "/vendor"
      end
    end
    Adapter.configure(opts, false, true)
    local entries = items()
    local before = vim.deepcopy(entries)
    local result = filtered(nil, nil, entries)
    assert.equals(2, #result[1].children)
    assert.equals(root .. "/main.cpp", result[1].children[1].path)
    assert.equals(root .. "/src", result[1].children[2].path)
    assert.same(before, entries)
    assert.equals(decorations, render("file", root .. "/main.h"))
    assert.equals(1, captures)
  end)

  it("keeps the tree root and flattens included children of excluded nesting parents", function()
    package.loaded.scoper.excluded_directory_matcher = function()
      return function()
        return true
      end
    end
    Adapter.configure(opts, false, true)
    local entries = items()
    entries[1].children = {
      {
        type = "file",
        path = root .. "/main.h",
        children = {
          { type = "file", path = root .. "/main.cpp", is_nested = true },
        },
      },
    }
    local result = filtered(nil, nil, entries)
    assert.equals(root, result[1].path)
    assert.equals(root .. "/main.cpp", result[1].children[1].path)
    assert.is_false(result[1].children[1].is_nested)
    assert.is_true(entries[1].children[1].children[1].is_nested)
  end)

  it("leaves other sources, unrelated roots and missing or disabled Scoper unchanged", function()
    Adapter.configure(opts, false, true)
    assert.same(items(), filtered("buffers"))
    assert.same(items(), filtered(nil, root .. "-other"))
    enabled = false
    scope_changed()
    assert.same(items(), filtered())
    package.loaded.scoper = nil
    assert.same(items(), filtered())
  end)

  it("fails open on predicate failures and retains folders without a directory API", function()
    Adapter.configure(opts, false, true)
    assert.equals(3, #filtered()[1].children)
    package.loaded.scoper = {
      snapshot = function()
        return { enabled = true, root = root }
      end,
      matcher = function()
        return function()
          error("unavailable")
        end
      end,
    }
    assert.same(items(), filtered())
  end)

  it("retries a transient snapshot failure on the next filter toggle", function()
    local snapshot, attempts = package.loaded.scoper.snapshot, 0
    package.loaded.scoper.snapshot = function()
      attempts = attempts + 1
      if attempts == 1 then error("not ready") end
      return snapshot()
    end
    Adapter.configure(opts, true, true)
    assert.same(items(), filtered())
    render("file", root .. "/main.h")
    assert.equals(1, attempts)
    Adapter.toggle_filter()
    Adapter.toggle_filter()
    assert.equals(3, #filtered()[1].children)
    assert.equals(2, attempts)
  end)

  it("refreshes filters independently and honors a runtime toggle across configuration", function()
    Adapter.configure(opts, false, true)
    for _ = 1, 3 do
      scope_changed()
    end
    assert.is_true(vim.wait(1000, function()
      return refreshes == 1
    end))
    assert.equals(0, redraws)
    Adapter.toggle_filter()
    assert.equals(2, refreshes)
    assert.same(items(), filtered())
    Adapter.configure(opts, false, true)
    assert.same(items(), filtered())
    Adapter.toggle_filter()
    assert.equals(3, #filtered()[1].children)
    enabled = false
    scope_changed()
    assert.is_true(vim.wait(1000, function()
      return refreshes == 4
    end))
    assert.same(items(), filtered())
  end)

  it("leaves the renderer alone until filtering is requested and releases it on disable", function()
    Adapter.setup(opts, false)
    local show = renderer.show_nodes
    Adapter.configure(opts, false, false)
    assert.equals(show, renderer.show_nodes)
    Adapter.toggle()
    assert.equals(show, renderer.show_nodes)
    Adapter.toggle_filter()
    assert.equals(3, #filtered()[1].children)
    Adapter.toggle_filter()
    assert.equals(show, renderer.show_nodes)
    assert.same(items(), filtered())
  end)

  it(
    "keeps a later renderer customization and retires its captured filter across toggles",
    function()
      Adapter.configure(opts, false, true)
      local previous = renderer.show_nodes
      local function custom(...)
        return previous(...)
      end
      renderer.show_nodes = custom
      Adapter.toggle_filter()
      assert.equals(custom, renderer.show_nodes)
      Adapter.toggle_filter()
      assert.equals(3, #filtered()[1].children)
      assert.same(items(), previous(items(), { name = "filesystem", path = root }))
      Adapter.toggle_filter()
      assert.equals(custom, renderer.show_nodes)
    end
  )

  it("consumes pending scope changes when a toggle already refreshes the whole tree", function()
    Adapter.configure(opts, { enabled = true, debounce_ms = 5 }, true)
    scope_changed()
    Adapter.toggle_filter()
    assert.equals(1, refreshes)
    assert.is_false(vim.wait(80, function()
      return redraws > 0 or refreshes > 1
    end))
  end)

  it("retires hooks retained by third-party wrappers", function()
    Adapter.configure(opts, true, true)
    local name, show = opts.filesystem.components.name, renderer.show_nodes
    opts.filesystem.components.name = function(...)
      return name(...)
    end
    renderer.show_nodes = function(...)
      return show(...)
    end
    Adapter.setup(opts, false)
    assert.same(items(), filtered())
    assert.equals(decorations, render("file", root .. "/main.h"))
    Adapter.configure(opts, true, true)
    assert.equals("- name", render("file", root .. "/main.h").text)
    assert.equals(3, #filtered()[1].children)
  end)

  it("reuses the root comparison across rows until the tree is rerooted", function()
    local normalize, calls = vim.fs.normalize, 0
    vim.fs.normalize = function(...)
      calls = calls + 1
      return normalize(...)
    end
    local ok, err = pcall(function()
      render("file", root .. "/a.h")
      local first = calls
      render("file", root .. "/b.h")
      assert.equals(first, calls)
      assert.equals(decorations, render("file", root .. "-other/a.h", root .. "-other"))
      assert.is_true(calls > first)
    end)
    vim.fs.normalize = normalize
    assert.is_true(ok, err)
  end)

  it("does not stack renderer wrappers and restores the original on teardown", function()
    Adapter.setup(opts, false)
    local original_renderer = renderer.show_nodes
    Adapter.configure(opts, false, true)
    local first = renderer.show_nodes
    Adapter.configure(opts, false, true)
    assert.is_not.equals(first, renderer.show_nodes)
    Adapter.setup(opts, false)
    assert.equals(original_renderer, renderer.show_nodes)
    package.loaded["neo-tree.sources.manager"] = nil
    Adapter.toggle_filter()
    assert.is_nil(package.loaded["neo-tree.sources.manager"])
  end)
end)

describe("Scoper filtering with the pinned Neo-tree renderer", function()
  local adapter, previous_scoper, previous_adapter, root, opts, command
  after_each(function()
    if command then pcall(command.execute, { action = "close", source = "filesystem" }) end
    if adapter then adapter.setup(opts, false) end
    package.loaded.scoper = previous_scoper
    package.loaded["config.scoper_explorer"] = previous_adapter
    if root then vim.fn.delete(root, "rf") end
  end)

  it("restores scanned entries after toggling and disabling scope", function()
    previous_scoper = package.loaded.scoper
    previous_adapter = package.loaded["config.scoper_explorer"]
    -- Load BufEnter consumers before installing the deliberately minimal Scoper stub.
    require("lazy").load({ plugins = { "neo-tree.nvim", "nvim-lspconfig" } })
    command = require("neo-tree.command")
    root = vim.fn.tempname() .. " space-λ"
    vim.fn.mkdir(root .. "/vendor", "p")
    vim.fn.writefile({}, root .. "/keep.cpp")
    vim.fn.writefile({}, root .. "/hide.h")
    vim.fn.writefile({}, root .. "/.hidden.cpp")
    local active = true
    package.loaded.scoper = {
      snapshot = function()
        return { root = root, enabled = active }
      end,
      matcher = function()
        return function(path)
          return path:match("%.cpp$") ~= nil
        end
      end,
      excluded_directory_matcher = function()
        return function(path)
          return path == root .. "/vendor"
        end
      end,
    }
    package.loaded["config.scoper_explorer"] = nil
    adapter = require("config.scoper_explorer")
    opts = {}
    adapter.configure(opts, false, true)
    local state = require("neo-tree.sources.manager").get_state("filesystem")
    state.follow_current_file.enabled = false
    state.filtered_items.visible = false
    state.filtered_items.hide_dotfiles = true
    command.execute({ action = "show", source = "filesystem", dir = root })
    local function visible(path)
      return state.tree and state.tree:get_node(root .. "/" .. path) ~= nil
    end
    assert.is_true(vim.wait(3000, function()
      return visible("keep.cpp")
    end))
    assert.is_false(visible("hide.h"))
    assert.is_false(visible("vendor"))
    assert.is_false(visible(".hidden.cpp"))
    adapter.toggle_filter()
    assert.is_true(vim.wait(3000, function()
      return visible("hide.h") and visible("vendor")
    end))
    adapter.toggle_filter()
    assert.is_true(vim.wait(3000, function()
      return not visible("hide.h")
    end))
    active = false
    scope_changed()
    assert.is_true(vim.wait(3000, function()
      return visible("hide.h") and visible("vendor")
    end))
    assert.is_false(visible(".hidden.cpp"))
  end)
end)
