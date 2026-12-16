-- Snacks also handles scrolling, which can load it at VeryLazy.
-- Leave automatic image handlers off so opening a file never triggers
-- a preview. config.images opens previews on explicit request.
local settings = require("config.settings")
local scroll_enabled = settings.boolean("mappings.navigation", true)
  and not settings.get("ui.reduced_motion", false)

return {
  "folke/snacks.nvim",
  lazy = true,
  event = scroll_enabled and "VeryLazy" or nil,
  opts = function()
    return {
      scroll = {
        enabled = scroll_enabled,
        animate = { duration = { step = 10, total = 155 }, easing = "inOutSine" },
      },
      image = {
        enabled = settings.get("images.enabled", false) == true,
        formats = {},
        doc = { enabled = false },
        math = { enabled = false },
        convert = { notify = false },
      },
    }
  end,
}
