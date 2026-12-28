-- Trouble resolves buf=0 against its main editor in the current tab,
-- even when the picker originates from the results panel or a float.
local choices = {}
local severity = vim.diagnostic.severity
for _, scope in ipairs({ "All buffers", "Current buffer" }) do
  local function add(label, level)
    table.insert(choices, {
      label = scope .. " · " .. label,
      filter = { buf = scope == "Current buffer" and 0 or nil, severity = level },
    })
  end
  add("All diagnostics")
  add("Errors", severity.ERROR)
  add("Warnings", severity.WARN)
  add("Errors and warnings", { severity.ERROR, severity.WARN })
end
table.insert(choices, { label = "Reset to all diagnostics" })

local api = vim.api
local generation = 0
return function()
  generation = generation + 1
  local request, answered = generation, false
  local tab = api.nvim_get_current_tabpage()
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  vim.ui.select(choices, {
    prompt = "Show diagnostics",
    format_item = function(choice)
      return choice.label
    end,
  }, function(choice)
    if answered or generation ~= request then return end
    answered = true
    if not choice or api.nvim_get_current_win() ~= win or api.nvim_get_current_buf() ~= buf then
      return
    end
    local trouble = require("trouble")
    -- open() reuses an existing view with its original section filters.
    -- Replace only this tab's diagnostics view, leaving list panels alone.
    trouble.close({ mode = "diagnostics" })
    -- Closing a focused panel can trigger window hooks or another selection.
    if generation ~= request or api.nvim_get_current_tabpage() ~= tab then return end
    trouble.open({ mode = "diagnostics", filter = vim.deepcopy(choice.filter) })
  end)
end
