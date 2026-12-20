-- Leave automatic image handlers off so opening a file never triggers
-- a preview. config.images opens previews on explicit request.
local settings = require("config.settings")

return {
  "folke/snacks.nvim",
  lazy = true,
  opts = function()
    return {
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
