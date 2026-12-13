-- The manual Windows job builds smoke.exe and its PDB in this temporary project.
local root, repo = vim.env.NATIVE_ROOT, vim.env.NATIVE_REPO
assert(root and repo and vim.fn.has("win32") == 1)
vim.opt.rtp:prepend(root .. "/dap")
dofile(repo .. "/tests/fixtures/clangd_scope.lua")

require("config.settings").configure({ debug = { mason_root = root .. "/mason" } })
require("config.dap").setup()
local dap = require("dap")
vim.api.nvim_win_set_cursor(0, { 2, 0 })
dap.toggle_breakpoint()
for cycle = 1, 2 do
  local exit_code
  dap.listeners.after.event_exited.native_smoke = function(_, event)
    exit_code = event.exitCode
  end
  dap.run({
    name = "PDB smoke",
    type = "codelldb",
    request = "launch",
    program = root .. "/smoke.exe",
    cwd = root,
    terminal = "console",
  })
  assert(
    vim.wait(30000, function()
      local session = dap.session()
      local frame = session and session.current_frame
      return frame
        and frame.line == 2
        and frame.source
        and vim.fs.basename(frame.source.path or ""):lower() == "smoke.cpp"
    end, 20),
    "PDB source breakpoint missed on launch " .. cycle
  )
  dap.continue()
  assert(
    vim.wait(15000, function()
      return exit_code == 0 and not dap.session()
    end, 20),
    "debuggee did not exit cleanly on launch " .. cycle
  )
end
print("Two clangd reloads and two CodeLLDB/PDB source breakpoint launches passed")
