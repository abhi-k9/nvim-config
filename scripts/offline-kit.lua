-- The kit builder runs this in a fresh profile, never in the user's editor.
-- Headless startup doesn't open a file or enter Insert mode. Explicitly
-- prepare the same optional tools a user would otherwise trigger later.
local function prepare()
  local missing = require("config.plugin_spec").missing()
  assert(#missing == 0, "Incomplete plugin installation: " .. table.concat(missing, ", "))
  local intent = require("config.tool_intent")
  local wanted = intent.resolved()
  local packages = {}
  for name, item in pairs(intent.packages(wanted.servers, wanted.packages)) do
    if item.enabled then
      table.insert(packages, item.version and name .. "@" .. item.version or name)
    end
  end
  table.sort(packages)
  if #packages > 0 then
    -- MasonInstall blocks in a headless editor and propagates failed installs.
    -- Avoid treating npm progress on stderr as a Vim error. Mason still
    -- reports package failures and the seed check verifies every receipt.
    table.insert(packages, 1, "--quiet")
    vim.cmd.MasonInstall({ args = packages })
  end
  if #wanted.parsers > 0 then require("nvim-treesitter").install(wanted.parsers):wait(600000) end
  if vim.env.NVIM_KIT_LUA ~= "1" then
    require("lazy").load({ plugins = { "blink.cmp" } })
    assert(
      vim.wait(60000, function()
        local matcher = package.loaded["blink.cmp.fuzzy"]
        return matcher and matcher.implementation_type == "rust"
      end, 100),
      "Blink native matcher unavailable. Check Git, curl and checksums or rebuild with --lua."
    )
  end
end

local ok, err = xpcall(prepare, debug.traceback)
if not ok then
  io.stderr:write(err .. "\n")
  vim.cmd("cquit 1")
end
vim.cmd("qa!")
