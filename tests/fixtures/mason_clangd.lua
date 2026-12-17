-- Exercise the pinned registry, receipt reader, and Scoper launcher without
-- depending on a preinstalled LLVM, a network registry or a user profile.
local f = vim.fn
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
  vim.lsp.config("clangd", { cmd = { "clangd" }, cmd_env = { KEEP = "yes" } })
  require("scoper").setup({ executable = false, lsp = { mode = "filtered", watch = false } })
  write(project .. "/clangd.exe", "workspace decoy")
  if win then
    -- Capture only the final spawn. The real cmd factory must reject the
    -- workspace executable, and must never run the launcher via cmd.exe.
    -- luacheck: push globals vim.lsp.rpc.start
    vim.lsp.rpc.start = function(argv)
      return argv[1]
    end
    -- luacheck: pop
  end
  local function expect(exe)
    local cfg = vim.lsp.config.clangd
    assert(vim.env.PATH == path and cfg.cmd_env.KEEP == "yes")
    if win then
      local ok, actual = pcall(cfg.cmd, {}, vim.tbl_extend("force", cfg, { root_dir = project }))
      if not exe then
        assert(not ok and tostring(actual):find("no trusted clangd", 1, true), tostring(actual))
      else
        assert(ok and require("config.util").same_directory_path(actual, exe), tostring(actual))
      end
    end
    local expected = exe
        and project .. ";" .. bin .. ";" .. vim.fs.dirname(exe) .. ";" .. root .. "/later"
      or path
    assert((cfg.cmd_env.PATH or path) == expected, vim.inspect(cfg.cmd_env))
  end
  expect(nil)
  require("config.mason_clangd").setup()
  expect(first)
  local second = version("release B")
  registry:emit("package:install:success", pkg)
  expect(second)
  receipt("../untrusted/clangd.exe")
  registry:emit("package:install:success", pkg)
  expect(nil)
  version("release B")
  registry:emit("package:install:success", pkg)
  expect(second)
  f.delete(wrapper)
  registry:emit("package:uninstall:success", pkg)
  expect(nil)
  vim.lsp.config("clangd", { cmd_env = { PATH = "user override" } })
  write(wrapper, "@exit /b 1")
  registry:emit("package:install:success", pkg)
  assert(vim.lsp.config.clangd.cmd_env.PATH == "user override")
end
local ok, err = xpcall(check, debug.traceback)
vim.api.nvim_set_current_dir(repo)
f.delete(root, "rf")
assert(ok, err)
print("Verified Mason clangd startup, update, invalid target, removal and custom PATH")
