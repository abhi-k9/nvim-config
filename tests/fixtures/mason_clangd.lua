-- Exercise the pinned registry, receipt reader, and Scoper launcher without
-- depending on a preinstalled LLVM, a network registry or a user profile.
local f = vim.fn
-- Run each configuration in its own editor. The upgrade worker below
-- changes only files, so no registry callback reaches the running client.
local script = vim.fs.abspath("tests/fixtures/mason_clangd.lua")
local function child(...)
  local result = vim
    .system({
      vim.v.progpath,
      "--headless",
      "-i",
      "NONE",
      "-u",
      "NONE",
      "-l",
      script,
      ...,
    })
    :wait(15000)
  assert(result.code == 0, result.stderr)
end
if arg[1] == "upgrade" then
  local previous, path, new_exe, target = arg[2], arg[3], arg[4], arg[5]
  local receipt = vim.json.decode(table.concat(f.readfile(path), "\n"))
  receipt.links.bin["clangd.cmd"] = target
  f.mkdir(vim.fs.dirname(new_exe), "p")
  assert(f.writefile({ "updated executable fixture" }, new_exe) == 0)
  assert(f.writefile({ vim.json.encode(receipt) }, path) == 0)
  assert(f.delete(previous) == 0)
  return
end
if not arg[2] then
  child(assert(arg[1]), "server")
  child(arg[1], "scoper")
end

local win = f.has("win32") == 1
local root = f.tempname() .. " clangd workspace"
local mason = root .. "/custom tool store"
local project = root .. "/project"
local repo = f.getcwd()
vim.opt.rtp:prepend(repo)
vim.opt.rtp:prepend(assert(arg[1]))
vim.opt.rtp:prepend(dofile(repo .. "/tests/scoper_checkout.lua")(repo))
local function write(path, data)
  f.mkdir(vim.fs.dirname(path), "p")
  assert(f.writefile({ data }, path) == 0)
end
local function check()
  f.mkdir(project, "p")
  vim.api.nvim_set_current_dir(project)
  package.loaded["fixture-registry"] = { clangd = "fixture-registry.clangd" }
  package.loaded["fixture-registry.clangd"] = {
    schema = "registry+v1",
    name = "clangd",
    description = "Fixture",
    homepage = "https://example.org",
    licenses = {},
    languages = {},
    categories = {},
    source = { id = "pkg:generic/clangd@1.0.0", build = { run = "exit 1" } },
    bin = { clangd = "unused" },
  }
  require("mason").setup({
    install_root_dir = mason,
    registries = { "lua:fixture-registry" },
  })
  local registry = require("mason-registry")
  assert(registry.refresh()) -- Only the in-memory Lua source above.
  local pkg = registry.get_package("clangd")
  local install = pkg:get_install_path()
  local bin = vim.fs.joinpath(mason, "bin")
  local wrapper = vim.fs.joinpath(bin, "clangd.cmd")
  write(wrapper, "@exit /b 1")
  local function receipt(target)
    write(
      pkg:get_receipt_path(),
      vim.json.encode({
        schema_version = "2.0",
        name = "clangd",
        links = {
          bin = { ["clangd.cmd"] = target },
        },
      })
    )
  end
  local function version(name)
    local target = name .. "/bin/clangd.exe"
    local path = vim.fs.joinpath(install, target)
    write(path, "native executable fixture")
    receipt(target)
    return path
  end
  local first = version("release A")
  local path = project .. ";" .. bin .. ";" .. root .. "/later"
  vim.env.PATH = path
  local opts = { mode = "filtered", watch = false }
  local server = arg[2] and { cmd_env = { KEEP = "yes" } } or {}
  local flagged = { "clangd", "--log=error" }
  if arg[2] == "server" then server.cmd = flagged end
  if arg[2] == "scoper" then opts.cmd = flagged end
  require("config.settings").configure({
    scoper = { lsp = opts },
    lsp = { servers = { clangd = server } },
  })
  vim.lsp.config("clangd", { cmd = { "clangd" } })
  vim.lsp.config("clangd", server)
  require("scoper").setup({ executable = false, lsp = opts })
  write(project .. "/clangd.exe", "workspace decoy")
  if win then
    -- Capture only the final spawn. The real cmd factory must reject the
    -- workspace executable, and must never run the launcher via cmd.exe.
    -- luacheck: push globals vim.lsp.rpc.start
    vim.lsp.rpc.start = function(argv)
      if arg[2] then assert(vim.tbl_contains(argv, "--log=error")) end
      return argv[1]
    end
    -- luacheck: pop
  end
  local function expect(exe, managed)
    local cfg = vim.deepcopy(vim.lsp.config.clangd)
    assert(vim.env.PATH == path)
    if arg[2] then assert(cfg.cmd_env.KEEP == "yes") end
    if win then
      local ok, actual = pcall(cfg.cmd, {}, vim.tbl_extend("force", cfg, { root_dir = project }))
      if not exe then
        assert(not ok and tostring(actual):find("no trusted clangd", 1, true), tostring(actual))
      else
        assert(ok and require("config.util").same_directory_path(actual, exe), tostring(actual))
      end
    end
    assert(rawget(cfg.cmd_env or {}, "PATH") == nil, "PATH frozen in client environment")
    local expected = path
    if managed then
      local pos = assert(path:find(bin, 1, true)) + #bin - 1
      expected = path:sub(1, pos) .. ";" .. vim.fs.dirname(managed) .. path:sub(pos + 1)
    end
    assert(((cfg.cmd_env or {}).PATH or path) == expected, vim.inspect(cfg.cmd_env))
  end
  expect(nil)
  require("config.mason_clangd").setup()
  expect(first, first)
  local original = path
  local llvm = root .. "/trusted SDK"
  local native = llvm .. "/clangd.exe"
  write(native, "native SDK fixture")
  path = llvm .. ";" .. original
  vim.env.PATH = path
  expect(native, first)
  path = original
  vim.env.PATH = path
  local target = "release B/bin/clangd.exe"
  local second = vim.fs.joinpath(install, target)
  child("upgrade", first, pkg:get_receipt_path(), second, target)
  expect(second, second)
  receipt("../untrusted/clangd.exe")
  expect(nil)
  version("release B")
  registry:emit("package:install:success", pkg)
  require("scoper.lsp").reconfigure()
  expect(second, second)
  f.delete(wrapper)
  expect(nil)
  registry:emit("package:uninstall:success", pkg)
  path = llvm .. ";" .. original
  vim.env.PATH = path
  expect(native)
  vim.lsp.config("clangd", { cmd_env = { PATH = "user override" } })
  write(wrapper, "@exit /b 1")
  registry:emit("package:install:success", pkg)
  assert(vim.lsp.config.clangd.cmd_env.PATH == "user override")
end
local ok, err = xpcall(check, debug.traceback)
vim.api.nvim_set_current_dir(repo)
f.delete(root, "rf")
assert(ok, err)
print("Verified Mason clangd argv, PATH order, cross-process upgrades, invalid targets and removal")
