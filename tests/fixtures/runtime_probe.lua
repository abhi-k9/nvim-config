-- Invoked after a real -u startup by config_runtime_spec. Use the loaded
-- function's source to detect a successful import from the wrong checkout.
local function path(p)
  return vim.fs.normalize(p, { plain = true })
end

local source = debug.getinfo(require("config.settings").get, "S").source
local expected = vim.env.EXPECTED_CHECKOUT .. "/lua/config/settings.lua"
assert(path(source:sub(2)) == path(expected), source)
assert(require("lazy").plugin_state("nvim-web-devicons").installed)
vim.cmd("Lazy reload nvim-web-devicons")
assert(require("nvim-web-devicons").get_icon("init.lua"))
assert(vim.treesitter.language.add("vim"))

-- Native file discovery expands patterns again. Exercise the documented
-- directory link with a defined variable in the underlying directory.
if vim.env.literal then
  local files = vim.api.nvim_get_runtime_file("lua/config/settings.lua", true)
  assert(#files == 1 and path(files[1]) == path(expected), vim.inspect(files))
end
io.stdout:write("literal checkout verified")
