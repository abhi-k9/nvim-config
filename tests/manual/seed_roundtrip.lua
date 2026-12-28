-- Run by seed_roundtrip.py in disposable native profiles.
local phase = assert(vim.env.SEED_PHASE)
if phase == "offline" then assert(vim.g.nvim_offline, "offline mode was not active") end
local langs = { "lua", "javascript" }
local ts = require("nvim-treesitter")
local site = vim.fn.stdpath("data") .. "/site"
if phase == "prepare" then
  ts.install(langs):wait(120000)
  vim.cmd("MasonInstall stylua lua-language-server")
  assert(
    vim.wait(120000, function()
      local registry = require("mason-registry")
      return registry.is_installed("stylua") and registry.is_installed("lua-language-server")
    end, 100),
    "StyLua or LuaLS did not install"
  )
elseif phase == "reinstall" then
  ts.uninstall({ "javascript" }):wait(60000)
  assert(not vim.uv.fs_stat(site .. "/queries/javascript"), "ZIP queries survived uninstall")
  assert(not vim.uv.fs_stat(site .. "/parser/javascript.so"), "parser survived uninstall")
  ts.install({ "javascript" }):wait(120000)
end

for _, lang in ipairs(langs) do
  local binary = site .. "/parser/" .. lang .. ".so"
  assert(vim.uv.fs_stat(binary), binary)
  vim.treesitter.language.add(lang, { path = binary })
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(
    buf,
    0,
    -1,
    false,
    { lang == "lua" and "return 42" or "const x = 42;" }
  )
  local query = vim.fs.joinpath(site, "queries", lang, "highlights.scm")
  local real_query = vim.fs.normalize(assert(vim.uv.fs_realpath(query), query))
  local data = vim.fs.normalize(assert(vim.uv.fs_realpath(vim.fn.stdpath("data"))))
  assert(
    vim.fs.relpath(data, real_query),
    "queries outside the active data directory: " .. real_query
  )
  assert(vim.treesitter.query.get(lang, "highlights"))
  vim.treesitter.start(buf, lang)
  assert(vim.treesitter.highlighter.active[buf])
  local tree = vim.treesitter.get_parser(buf, lang):parse()[1]
  assert(not tree:root():has_error())
  vim.api.nvim_buf_delete(buf, { force = true })
end
local stylua = vim.fn.exepath("stylua")
assert(vim.fs.relpath(vim.fs.joinpath(vim.fn.stdpath("data"), "mason"), stylua), stylua)
local version = vim.system({ stylua, "--version" }):wait(5000)
assert(version.code == 0 and version.signal == 0, version.stderr)
