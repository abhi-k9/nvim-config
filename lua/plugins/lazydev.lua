-- LazyDev supplies lua_ls with the Neovim and plugin types a Lua file uses.
-- lua/plugins/completion.lua adds its Blink source only in Lua buffers.

return {
  {
    "folke/lazydev.nvim",
    ft = "lua",
    opts = {
      library = {
        -- Load luv's type definitions when code references vim.uv.
        { path = "${3rd}/luv/library", words = { "vim%.uv" } },
        -- Use a mods filter to load another library only when required.
        --   { path = "wezterm-types", mods = { "wezterm" } },
      },
    },
  },
}
