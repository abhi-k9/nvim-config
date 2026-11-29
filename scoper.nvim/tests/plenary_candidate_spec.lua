-- Run the dependency's platform-specific regressions on both native CI runners.
local file = vim.api.nvim_get_runtime_file("lua/plenary/path.lua", false)[1]
local root = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(file)))
dofile(root .. "/tests/plenary/relative_separators_spec.lua")
