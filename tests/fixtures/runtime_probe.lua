-- Invoked after a real -u startup by config_runtime_spec. Use the loaded
-- function's source to detect a successful import from the wrong checkout.
local function path(p)
  return vim.fs.normalize(p, { plain = true })
end

local source = debug.getinfo(require("config.settings").get, "S").source
local checkout = vim.env.EXPECTED_CHECKOUT
if vim.env.literal then
  -- The launcher chooses a stable spelling. Verify the actual checkout
  -- independently before checking that Lua and :runtime use that spelling.
  local profile = vim.fn.stdpath("config")
  assert(vim.uv.fs_realpath(profile) == assert(vim.uv.fs_realpath(checkout)), profile)
  checkout = profile
end
local expected = checkout .. "/lua/config/settings.lua"
assert(path(source:sub(2)) == path(expected), source)
-- The manager already adds the selected profile and the fallback theme.
-- Only an external -u checkout needs an extra runtime entry.
local options = require("lazy.core.config").options
local extra = vim.env.literal and {} or { checkout }
assert(
  vim.deep_equal(options.performance.rtp.paths, extra),
  vim.inspect(options.performance.rtp.paths)
)
assert(vim.deep_equal(options.install.colorscheme, { "catppuccin", "habamax" }))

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
