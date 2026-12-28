-- Hermetic index-content checks: fake linters reject a marker, so these
-- exercise Git/path handling rather than needing luacheck or StyLua.
local hook = vim.fn.getcwd() .. "/.githooks/pre-commit"
local git = vim.fn.exepath("git")
local dirs = {}

local function run(args, opts)
  return vim.system(args, vim.tbl_extend("force", { text = true }, opts or {})):wait()
end

local function check(path, staged, working, broken_export)
  local dir = vim.fn.tempname()
  dirs[#dirs + 1] = dir
  vim.fn.mkdir(dir .. "/bin", "p")
  assert.equals(0, run({ git, "init", "-q", dir }).code)
  local function write(relative, content)
    vim.fn.mkdir(vim.fn.fnamemodify(dir .. "/" .. relative, ":h"), "p")
    vim.fn.writefile(vim.split(content, "\n", { plain = true }), dir .. "/" .. relative)
  end
  write("scripts/check-docs.sh", 'test "$(cat guide.txt)" = documented')
  write("guide.txt", "documented")
  -- Use the real offline inventory so a stale lock in the index cannot
  -- pass because the working tree already contains the corrected pin.
  assert(
    vim.uv.fs_copyfile("scripts/audit-dependencies.py", dir .. "/scripts/audit-dependencies.py")
  )
  vim.fn.mkdir(dir .. "/docs/cheatsheets", "p")
  for _, file in ipairs({
    "scripts/keymap-index.py",
    "docs/cheatsheets/keymaps.html",
    "docs/cheatsheets/keymaps.json",
  }) do
    assert(vim.uv.fs_copyfile(file, dir .. "/" .. file))
  end
  write("lua/config/lazy.lua", "")
  -- Keep this fixture independent of the Mason defaults in the real plugin spec.
  write(
    "scripts/audit-node-requirements.py",
    [[
import pathlib, sys
assert sys.argv[1:] == ["offline", "--check-docs", "--actionable"]
assert pathlib.Path("node.txt").read_text().strip() == "current"
]]
  )
  write("node.txt", "current")
  write("lua/plugins/example.lua", 'return { "example/repo" }')
  write("docs/configuration/config-reference.md", "| `example/repo` | example |")
  write("lazy-lock.json", vim.json.encode({ repo = { branch = "main", commit = ("a"):rep(40) } }))
  assert.equals(0, run({ git, "-C", dir, "add", "." }).code)
  if staged then
    write(path, staged)
  else
    -- The index stores the link itself. Its target is outside the snapshot.
    assert(vim.uv.fs_symlink(dir .. "/guide.txt", dir .. "/" .. path))
  end
  assert.equals(0, run({ git, "-C", dir, "add", "--", path }).code)
  if working then write(path, working) end
  for _, tool in ipairs({ "luacheck", "stylua" }) do
    write(
      "bin/" .. tool,
      '#!/usr/bin/env bash\nfor arg in "$@"; do [[ $arg != --*.lua ]] || exit 1; done\ninput=$(cat)\n[[ $input != *INVALID_LUA* ]]\n'
    )
    vim.fn.setfperm(dir .. "/bin/" .. tool, "rwxr-xr-x")
  end
  if broken_export then
    write(
      "bin/git",
      "#!/usr/bin/env bash\nif [[ $1 == checkout-index ]]; then exit 1; fi\nexec "
        .. vim.fn.shellescape(git)
        .. ' "$@"\n'
    )
    vim.fn.setfperm(dir .. "/bin/git", "rwxr-xr-x")
  end
  local sep = vim.fn.has("win32") == 1 and ";" or ":"
  return run({ "bash", hook }, { cwd = dir, env = { PATH = dir .. "/bin" .. sep .. vim.env.PATH } })
end

describe("pre-commit staged file handling", function()
  after_each(function()
    for _, dir in ipairs(dirs) do
      vim.fn.delete(dir, "rf")
    end
    dirs = {}
  end)

  it("rejects invalid staged content with a Unicode filename", function()
    assert.equals(1, check("café.lua", "INVALID_LUA").code)
  end)

  local posix_filename_it = vim.fn.has("win32") == 0 and it or pending
  posix_filename_it("rejects invalid staged content with a POSIX newline filename", function()
    assert.equals(1, check("line\nbreak.lua", "INVALID_LUA").code)
  end)

  posix_filename_it(
    "rejects invalid staged content with double quotes in a POSIX filename",
    function()
      assert.equals(1, check('a"b.lua', "INVALID_LUA").code)
    end
  )

  posix_filename_it("does not feed a symlink target to the staged Lua checks", function()
    local result = check("link.lua")
    assert.equals(1, result.code)
    assert.matches("symlink", result.stderr)
  end)

  it("checks the index when the working copy was already corrected", function()
    assert.equals(1, check("staged.lua", "INVALID_LUA", "local valid = true").code)
  end)

  it("passes a leading dash in a filename as data to both linters", function()
    assert.equals(0, check("--fixture.lua", "return {}").code)
  end)

  it("accepts valid staged content with spaces in the filename", function()
    assert.equals(0, check("has spaces.lua", "local valid = true").code)
  end)

  it("checks documentation drift in the index in both directions", function()
    assert.equals(1, check("guide.txt", "drift", "documented").code)
    assert.equals(0, check("guide.txt", "documented", "drift").code)
  end)

  it("rejects a stale staged keymap index even after fixing the working copy", function()
    local path = "docs/cheatsheets/keymaps.json"
    local index = table.concat(vim.fn.readfile(path), "\n")
    local result = check(path, "[]", index)
    assert.equals(1, result.code)
    assert.matches("Stale keymap index", result.stderr)
    assert.equals(0, check(path, index, "[]").code)
  end)

  it("checks the staged plugin source even when both repositories share a lock name", function()
    local file = "lua/plugins/example.lua"
    local valid, stale = 'return { "example/repo" }', 'return { "other/repo" }'
    local rejected = check(file, stale, valid)
    assert.equals(1, rejected.code)
    assert.is_truthy(rejected.stderr:find("undeclared plugin example/repo", 1, true))
    assert.equals(0, check(file, valid, stale).code)
  end)

  it("checks the staged Node inventory even when the guide has been repaired", function()
    local file, valid = "node.txt", "current"
    assert.equals(1, check(file, "stale", valid).code)
    assert.equals(0, check(file, valid, "stale").code)
  end)

  it("propagates a failed index checkout", function()
    assert.equals(1, check("valid.lua", "local valid = true", nil, true).code)
  end)
end)

describe("documentation layout guard", function()
  local source = vim.fn.getcwd()
  local in_checkout = run({ git, "rev-parse", "--is-inside-work-tree" }, { cwd = source }).code == 0
  local checkout_it = in_checkout and it or pending
  checkout_it("accepts both Git checkout forms and still detects an undocumented file", function()
    local root = vim.fn.tempname()
    local clone, linked = root .. "/clone", root .. "/linked"
    local ok, err = pcall(function()
      local copied = run({ git, "clone", "-q", "--no-local", "--depth=1", source, clone })
      assert.equals(0, copied.code, copied.stderr)
      local added = run({ git, "-C", clone, "worktree", "add", "-q", "--detach", linked })
      assert.equals(0, added.code, added.stderr)
      assert.equals("file", vim.uv.fs_stat(linked .. "/.git").type)
      for _, path in ipairs({ clone, linked }) do
        -- Exercise the current guard even when the change has not been committed.
        assert(
          vim.uv.fs_copyfile(source .. "/scripts/check-docs.sh", path .. "/scripts/check-docs.sh")
        )
        vim.fn.writefile({ "{}" }, path .. "/local.json")
        local function guard()
          return run({ "sh", "scripts/check-docs.sh" }, { cwd = path })
        end
        local clean = guard()
        assert.equals(0, clean.code, clean.stderr)
        vim.fn.writefile({}, path .. "/unlisted-fixture.txt")
        local drift = guard()
        assert.equals(1, drift.code)
        assert.matches("layout tree is missing: unlisted%-fixture.txt", drift.stderr)
      end
    end)
    vim.fn.delete(root, "rf")
    assert.is_true(ok, tostring(err))
  end)
end)
