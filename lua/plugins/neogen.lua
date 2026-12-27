-- <leader>cd asks Neogen to read the nearest declaration with Tree-sitter
-- and generate a documentation comment. Use Tab and Shift-Tab to move
-- between placeholders. C, C++ and CUDA use Doxygen.
-- CUDA keeps the fork's default convention and needs its own parser.
-- The separate doxygen parser highlights tags in C and C++ comments.

return {
  {
    "abhi-k9/neogen",
    dependencies = { "nvim-treesitter/nvim-treesitter" },
    cmd = "Neogen",
    keys = {
      -- Use :Neogen class, :Neogen type or :Neogen file to specify a target.
      {
        "<leader>cd",
        function()
          require("neogen").generate()
        end,
        desc = "Generate doc comment",
      },
    },
    opts = function()
      return {
        enabled = true,
        -- Use the same Tab and Shift-Tab jumps as Blink completions.
        snippet_engine = "nvim",
        languages = {
          c = { template = { annotation_convention = "doxygen" } },
          cpp = { template = { annotation_convention = "doxygen" } },
          -- Set template.annotation_convention here for other languages.
          -- Omitted languages keep Neogen's defaults.
        },
      }
    end,
  },
}
