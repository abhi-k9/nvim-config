-- Use the locked plugin and the actual :Lazy command. A setup stub cannot
-- reproduce the ungrouped callback created when the module is first read.
local name = "nvim-web-devicons"
local function listeners()
  return vim.api.nvim_get_autocmds({ event = "OptionSet", pattern = "background" })
end

describe("file icon reloads", function()
  it(
    "keeps one live refresh and preserves other registrations, even of the same function",
    function()
      local original = require(name)
      local alias = vim.api.nvim_create_autocmd("OptionSet", {
        pattern = "background",
        callback = original.refresh,
      })
      local calls = 0
      local user = vim.api.nvim_create_autocmd("OptionSet", {
        pattern = "background",
        callback = function()
          calls = calls + 1
        end,
      })
      local before = #listeners()
      for _ = 1, 5 do
        vim.cmd("Lazy reload " .. name)
      end
      local current = require(name)
      assert.is_true(current ~= original)
      assert.equals(before, #listeners())
      local live = 0
      for _, listener in ipairs(listeners()) do
        if listener.callback == current.refresh then live = live + 1 end
        if listener.callback == original.refresh then assert.equals(alias, listener.id) end
      end
      assert.equals(1, live)
      vim.api.nvim_del_autocmd(alias)
      -- The Plenary child can still be in startup, when automatic OptionSet
      -- events are suppressed. Deliver the event explicitly in either case.
      local background = vim.o.background
      vim.o.background = background == "light" and "dark" or "light"
      vim.api.nvim_exec_autocmds("OptionSet", { pattern = "background" })
      local variant = vim.o.background == "light" and "icons-light" or "icons-default"
      local expected = require(name .. "." .. variant).icons_by_file_extension
      assert.is_true(current.get_icons_by_extension().lua == expected.lua)
      assert.is_truthy(current.get_icon("file.unknown_extension"))
      assert.is_true(calls > 0)
      vim.o.background = background
      vim.api.nvim_del_autocmd(user)
    end
  )
end)
