-- Run by seed_roundtrip.py in disposable native profiles.
local phase = assert(vim.env.SEED_PHASE)
local langs = { "lua", "javascript" }
local ts = require("nvim-treesitter")
local site = vim.fn.stdpath("data") .. "/site"
if phase == "prepare" then
  ts.install(langs):wait(120000)
  vim.cmd("MasonInstall stylua")
  assert(
    vim.wait(120000, function()
      return require("mason-registry").is_installed("stylua")
    end, 100),
    "StyLua did not install"
  )
elseif phase == "reinstall" then
  ts.uninstall({ "javascript" }):wait(60000)
  assert(not vim.uv.fs_stat(site .. "/queries/javascript"), "ZIP queries survived uninstall")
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
  vim.treesitter.start(buf, lang)
  assert(vim.treesitter.highlighter.active[buf])
  local tree = vim.treesitter.get_parser(buf, lang):parse()[1]
  assert(not tree:root():has_error())
  vim.api.nvim_buf_delete(buf, { force = true })
end
assert(vim.system({ "stylua", "--version" }):wait(5000).code == 0)
