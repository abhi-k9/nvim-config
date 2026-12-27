-- Editing plugins for pairs, motions, indentation and Markdown.
-- Neovim handles gc/gcc directly and uses Tree-sitter queries to choose
-- the right comment syntax for embedded languages.

local settings = require("config.settings")

return {
  -- -------------------------------------------------------------------------
  -- With highlighting active, autopairs can skip the nodes listed below.
  -- Ordinary pairing rules still work without a parser.
  -- -------------------------------------------------------------------------
  {
    "windwp/nvim-autopairs",
    event = "InsertEnter",
    opts = {
      check_ts = true,
      ts_config = {
        lua = { "string" },
        javascript = { "template_string" },
      },
      fast_wrap = { -- alt-e to wrap surrounding text in a pair
        map = "<M-e>",
        chars = { "{", "[", "(", '"', "'" },
        pattern = [=[[%'%"%>%]%)%}%,]]=],
        end_key = "$",
        keys = "qwertyuiopzxcvbnmasdfghjkl",
        check_comma = true,
        highlight = "Search",
        highlight_grey = "Comment",
      },
    },
  },

  -- Let Neoscroll center half pages as part of the motion so repeated
  -- presses extend the destination. Keep native row and full-page distances.
  {
    "abhi-k9/neoscroll.nvim",
    branch = "master",
    event = "VeryLazy",
    cond = function()
      return settings.boolean("mappings.navigation", true)
        and not settings.get("ui.reduced_motion", false)
    end,
    opts = {
      mappings = { "<C-d>", "<C-u>", "<C-f>", "<C-b>", "zt", "zz", "zb" },
      center_half_page = true,
      native_full_page = true,
      hide_cursor = false,
      excluded_buftypes = { "terminal", "prompt", "nofile" },
      duration = function(ctx)
        -- Keep centering even when a large file should move immediately.
        if vim.b[vim.api.nvim_win_get_buf(ctx.winid)].big_file then return 0 end
        return math.min(155, 10 * ctx.distance)
      end,
      easing = function(t)
        return (1 - math.cos(math.pi * t)) / 2
      end,
    },
  },

  -- -------------------------------------------------------------------------
  -- Flash labels a jump target. After an operator, the jump supplies its
  -- motion. For example, ds starts a jump that sets the deletion range.
  -- -------------------------------------------------------------------------
  {
    "abhi-k9/flash.nvim",
    branch = "main",
    event = "VeryLazy",
    opts = {
      -- Give the same match a different label in each visible split.
      search = { window_labels = true },
      modes = {
        -- Macros rely on native f/F/t/T staying on one line and stopping
        -- replay on failure. Leave their repeat keys native too.
        char = { enabled = false },
      },
    },
    keys = {
      -- stylua: ignore start
      { "s",     mode = { "n", "x", "o" }, function() require("flash").jump() end,              desc = "Flash" },
      { "S",     mode = { "n", "x", "o" }, function() require("flash").treesitter() end,         desc = "Flash treesitter" },
      { "r",     mode = "o",               function() require("flash").remote() end,             desc = "Remote flash" },
      { "R",     mode = { "o", "x" },      function() require("flash").treesitter_search() end,  desc = "Treesitter search" },
      { "<c-s>", mode = { "c" },           function() require("flash").toggle() end,             desc = "Toggle flash search" },
      -- stylua: ignore end
    },
  },

  -- -------------------------------------------------------------------------
  -- blink.indent draws indent guides and highlights the current scope.
  -- Its [i and ]i bindings jump to the scope boundaries, replacing Neovim's
  -- keyword lookup keys.
  -- -------------------------------------------------------------------------
  {
    "saghen/blink.indent",
    config = function(_, opts)
      require("config.indent_guides").setup(opts)
    end,
    event = { "BufReadPost", "BufNewFile" },
    opts = {
      -- Tree-sitter owns ai/ii for conditionals. The default indent
      -- objects would replace them globally on the first file read.
      mappings = { object_scope = "iI", object_scope_with_border = "aI" },
      static = {
        enabled = true,
        char = "│",
        priority = 1,
        highlights = { "BlinkIndent" },
      },
      scope = {
        enabled = true,
        char = "│",
        priority = 1024,
        highlights = {
          "BlinkIndentRed",
          "BlinkIndentYellow",
          "BlinkIndentBlue",
          "BlinkIndentOrange",
          "BlinkIndentGreen",
          "BlinkIndentViolet",
          "BlinkIndentCyan",
        },
      },
    },
  },

  -- -------------------------------------------------------------------------
  -- Use gz for mini.surround so Flash can handle s immediately without
  -- waiting for another key. Keep Lazy's triggers and the mappings below
  -- in sync. For example, gzaiw" adds quotes around the current word and
  -- gzdt removes a surrounding HTML tag.
  -- -------------------------------------------------------------------------
  {
    "nvim-mini/mini.surround",
    -- Match the pinned plugin's modes so the first use works before setup.
    keys = {
      { "gza", mode = { "n", "x" }, desc = "Surround Add" },
      { "gzd", desc = "Surround Delete" },
      { "gzr", desc = "Surround Replace" },
      { "gzf", mode = { "n", "x", "o" }, desc = "Surround Find" },
      { "gzF", mode = { "n", "x", "o" }, desc = "Surround Find left" },
      { "gzh", desc = "Surround Highlight" },
      {
        "gzn",
        function()
          require("mini.surround").update_n_lines()
        end,
        desc = "Surround search distance",
      },
    },
    opts = {
      mappings = {
        -- stylua: ignore start
        add            = "gza",
        delete         = "gzd",
        find           = "gzf",
        find_left      = "gzF",
        highlight      = "gzh",
        replace        = "gzr",
        -- stylua: ignore end
      },
    },
  },

  -- -------------------------------------------------------------------------
  {
    "nvim-mini/mini.splitjoin",
    keys = {
      {
        "gS",
        function()
          require("config.splitjoin")(false)
        end,
        desc = "Split or join arguments",
      },
      {
        "gS",
        ":<C-u>lua require('config.splitjoin')(true)<CR>",
        mode = "x",
        desc = "Split or join selected arguments",
      },
    },
    opts = { mappings = { toggle = "" } },
  },

  -- -------------------------------------------------------------------------
  -- mini.align adds alignment on demand. Select lines and press ga= to
  -- align assignments, or use gaip= for the current paragraph. gA previews
  -- the result. Use :ascii for the character information normally on ga.
  -- -------------------------------------------------------------------------
  {
    "nvim-mini/mini.align",
    keys = {
      { "ga", mode = { "n", "x" }, desc = "Align (interactive)" },
      { "gA", mode = { "n", "x" }, desc = "Align with preview" },
    },
    opts = {},
  },

  -- -------------------------------------------------------------------------
  -- Jumps use comment syntax. Searches include strings and long lines.
  -- Keep the default ripgrep flags for byte columns and literal filenames.
  -- -------------------------------------------------------------------------
  {
    "abhi-k9/todo-comments.nvim",
    branch = "main",
    event = { "BufReadPost", "BufNewFile" },
    -- Also accept a direct list command before opening the first file.
    cmd = { "TodoQuickFix", "TodoLocList", "TodoTelescope", "TodoTrouble" },
    keys = {
      {
        "]t",
        function()
          require("todo-comments").jump_next()
        end,
        desc = "Next TODO marker",
      },
      {
        "<leader>xt",
        function()
          vim.cmd(vim.fn.exists(":Trouble") == 2 and "Trouble todo toggle" or "TodoQuickFix")
        end,
        desc = "TODO markers (Trouble or quickfix)",
      },
      -- stylua: ignore start
      { "[t", function() require("todo-comments").jump_prev() end, desc = "Previous TODO marker" },
      { "<leader>fT", "<cmd>TodoTelescope<cr>",                    desc = "TODO markers (Telescope)" },
      -- stylua: ignore end
    },
    opts = {},
  },

  -- -------------------------------------------------------------------------
  -- Use :RenderMarkdown toggle to preview formatting while editing.
  -- The cursor line shows the source. Tree-sitter supplies the markdown
  -- and markdown_inline parsers (see plugins/treesitter.lua). The save
  -- hook in config.autocmds.editing preserves Markdown's two-space breaks.
  -- -------------------------------------------------------------------------
  {
    "MeanderingProgrammer/render-markdown.nvim",
    ft = { "markdown" },
    dependencies = {
      "nvim-treesitter/nvim-treesitter",
      "nvim-tree/nvim-web-devicons",
    },
    -- Without a patched font, keep code and table formatting and use
    -- plain text for headings, checkboxes, links and quotes.
    opts = function()
      -- The renderer defaults to 10 MB. Follow the host's per-read limit
      -- too, including :edit! on an already attached Markdown buffer.
      local opts = {
        ignore = function(buf)
          return vim.b[buf].big_file == true
        end,
        on = {
          attach = function(ctx)
            local suspended = false
            vim.api.nvim_create_autocmd("BufReadPost", {
              buffer = ctx.buf,
              callback = function()
                local render = require("render-markdown")
                if vim.b[ctx.buf].big_file then
                  if render.get(ctx.buf) then
                    suspended = true
                    render.buf_disable()
                  end
                elseif suspended then
                  suspended = false
                  if render.get() then render.buf_enable() end
                end
              end,
            })
          end,
        },
      }
      if settings.get("ui.icons", true) ~= false then return opts end
      return vim.tbl_extend("force", opts, {
        heading = { icons = { "# ", "## ", "### ", "#### ", "##### ", "###### " }, sign = false },
        code = { language_icon = false, sign = false },
        sign = { enabled = false },
        checkbox = { enabled = false },
        link = { enabled = false },
        quote = { enabled = false },
      })
    end,
  },
}
