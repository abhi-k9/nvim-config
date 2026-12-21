-- Snacks also supplies the URL formatter for explicit Git permalink actions.
-- Leave automatic image handlers off so opening a file never triggers
-- a preview. config.images opens previews on explicit request.
local settings = require("config.settings")

return {
  "folke/snacks.nvim",
  lazy = true,
  keys = {
    {
      "<leader>gy",
      function()
        require("config.permalink")(false)
      end,
      mode = { "n", "x" },
      desc = "Copy Git permalink",
    },
    {
      "<leader>gY",
      function()
        require("config.permalink")(true)
      end,
      mode = { "n", "x" },
      desc = "Open Git permalink",
    },
  },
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
