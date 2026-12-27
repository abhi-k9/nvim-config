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
  assert(result.signal == 0 and result.code == 0, result.stderr)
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

assert(f.has("win32") == 1, "this fixture exercises native Windows lookup")
local root = f.tempname() .. " clangd workspace"
local mason = root .. "/custom tool store λ"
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
  local function receipt(target, schema)
    write(
      pkg:get_receipt_path(),
      vim.json.encode({
        schema_version = schema or "2.0",
        name = "clangd",
        links = {
          bin = { [schema == "1.0" and "clangd" or "clangd.cmd"] = target },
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
  local path = project .. ";.;relative;" .. bin
  vim.env.PATH = path
  local opts = { mode = arg[2] == "server" and "selected" or "filtered", watch = false }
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
  require("scoper").setup(require("plugins.scoper")[1].opts())
  write(project .. "/clangd.exe", "workspace decoy")
  write(project .. "/relative/clangd.exe", "relative decoy")
  -- Capture only the final launch. A missing or invalid package must
  -- never pass the .cmd wrapper or a workspace decoy to the transport.
  local override, launched
  local function unexpected()
    error("the launch fixture must not exchange LSP messages")
  end
  -- luacheck: push globals vim.lsp.rpc.start
  vim.lsp.rpc.start = function(argv, _, options)
    if arg[2] then assert(vim.tbl_contains(argv, "--log=error")) end
    assert((options.env or {}).PATH == override, "unexpected server PATH")
    if arg[2] then assert(options.env.KEEP == "yes") end
    -- Scoper observes shutdown via the RPC object returned by Neovim.
    -- Record argv separately so the adapter can install its callbacks.
    launched = argv[1]
    return { request = unexpected, notify = unexpected }
  end
  -- luacheck: pop
  local function expect(exe)
    local cfg = vim.deepcopy(vim.lsp.config.clangd)
    cfg.root_dir = project
    assert(type(cfg.cmd) == "function")
    assert((cfg.cmd_env or {}).PATH == override, "server PATH changed")
    launched = nil
    local ok, rpc = pcall(cfg.cmd, {}, cfg)
    if not exe then
      assert(not ok and tostring(rpc):find("no trusted clangd", 1, true), tostring(rpc))
      assert(not launched, "unexpected launch: " .. tostring(launched))
    else
      assert(ok and type(rpc) == "table", tostring(rpc))
      assert(require("config.util").same_directory_path(launched, exe), tostring(launched))
    end
    assert(vim.env.PATH == path, "editor PATH changed")
  end
  local function set_path(value)
    path = value
    vim.env.PATH = value
  end
  expect(first)
  local original = path
  local llvm = root .. "/trusted SDK"
  local native = llvm .. "/clangd.exe"
  write(native, "native SDK fixture")
  set_path(llvm .. ";" .. original)
  expect(native)
  set_path(original .. ";" .. llvm)
  expect(first)
  set_path(llvm)
  expect(native)
  set_path(original)

  local target = "release B/bin/clangd.exe"
  local second = vim.fs.joinpath(install, target)
  child("upgrade", first, pkg:get_receipt_path(), second, target)
  expect(second)
  for _, schema in ipairs({ "1.0", "1.1", "2.0" }) do
    receipt(target:gsub("/", "\\"), schema)
    expect(second)
  end
  write(vim.fs.joinpath(install, "../untrusted/clangd.exe"), "escaping decoy")
  receipt("../untrusted/clangd.exe")
  expect(nil)
  write(pkg:get_receipt_path(), "{truncated")
  expect(nil)
  set_path(original .. ";" .. llvm)
  expect(native)
  set_path(original)
  assert(f.delete(pkg:get_receipt_path()) == 0)
  expect(nil)
  receipt(target)
  require("scoper.lsp").reconfigure()
  expect(second)
  assert(f.delete(wrapper) == 0)
  expect(nil)
  assert(f.delete(install, "rf") == 0)
  write(wrapper, "@exit /b 1")
  expect(nil)
  local third = version("release C")
  expect(third)

  -- Explicit server settings take precedence over the editor environment.
  override = llvm
  vim.lsp.config("clangd", { cmd_env = { PATH = override } })
  expect(native)
  override = project
  vim.lsp.config("clangd", { cmd_env = { PATH = override } })
  expect(nil)
  opts.cmd = { vim.v.progpath, "--log=error" }
  require("scoper").setup({ executable = false, lsp = opts })
  expect(vim.v.progpath)
end
local ok, err = xpcall(check, debug.traceback)
vim.api.nvim_set_current_dir(repo)
f.delete(root, "rf")
assert(ok, err)
print(
  "Verified Scoper clangd argv, PATH precedence, external upgrade, historical and invalid receipts, reinstall and explicit overrides"
)
