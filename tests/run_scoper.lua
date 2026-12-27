-- Keep the upstream runner, its child initializer and its test dependencies
-- together. Any focused spec argument is relative to the plugin checkout.
local checkout = dofile("tests/scoper_checkout.lua")(vim.fn.getcwd())
-- The upstream runner bootstraps its own Plenary after our checkout
-- check. An explicit offline run must also keep that clone off the network.
if vim.env.NVIM_OFFLINE == "1" then
  vim.env.GIT_NO_LAZY_FETCH = "1"
  vim.env.GIT_ALLOW_PROTOCOL = "file"
end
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
