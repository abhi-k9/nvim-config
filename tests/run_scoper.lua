-- Keep the upstream runner, its child initializer and its test dependencies
-- together. Any focused spec argument is relative to the plugin checkout.
vim.env.SCOPER_STATE_DIR = nil
vim.env.SCOPER_EXECUTABLE = nil
local checkout = dofile("tests/scoper_checkout.lua")(vim.fn.getcwd())
vim.api.nvim_set_current_dir(checkout)
dofile(checkout .. "/tests/run.lua")
