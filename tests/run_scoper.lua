-- Keep the upstream runner, its child initializer and its test dependencies
-- together. Any focused spec argument is relative to the plugin checkout.
vim.env.SCOPER_STATE_DIR = nil
vim.env.SCOPER_EXECUTABLE = nil
local checkout = dofile("tests/scoper_checkout.lua")(vim.fn.getcwd())
-- Retain offline cache reuse without Git. When available, verify tracked
-- files too, before handing control to the cached test entry point.
if vim.fn.executable("git") == 1 then
  local result = vim.system({ "git", "-C", checkout, "diff", "--quiet", "HEAD", "--" }):wait(5000)
  assert(
    result.code == 0 and result.signal == 0,
    "Cannot verify a clean Scoper cache: " .. checkout
  )
end
vim.api.nvim_set_current_dir(checkout)
dofile(checkout .. "/tests/run.lua")
