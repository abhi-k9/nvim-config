-- lua/plugins/ui.lua
--
-- Scope and Bufferline load before session restore. Lualine handles LSP
-- progress on VeryLazy. File splits use the native winbar in autocmds/editing.lua.

local icons = require("config.icons")
local settings = require("config.settings")

local function bufferline_highlights()
  if not (vim.g.colors_name or ""):match("^catppuccin") then return {} end
  local ok, theme = pcall(require, "catppuccin.special.bufferline")
  return ok and theme.get_theme()() or {}
end

-- fg of a highlight group as a lualine colour, so it follows the
-- colorscheme.
local function hl_fg(name)
  local fg = vim.api.nvim_get_hl(0, { name = name, link = false }).fg
  return fg and { fg = ("#%06x"):format(fg) } or nil
end

-- The bundled Trouble extension requires trouble.config during redraw,
-- even for a restored filetype with no live panel. Read the mode published
-- on the panel window and leave unrelated scratch buffers blank.
local function trouble_mode()
  local panel = vim.w.trouble
  local mode = type(panel) == "table" and panel.mode
  if type(mode) ~= "string" then return "" end
  return (mode:gsub("%W", " "):gsub("%f[%w]%l", string.upper))
end

return {
  -- -------------------------------------------------------------------------
  -- nvim-web-devicons — file-type icons. Used by lualine, bufferline,
  -- telescope, trouble, etc. Loaded as a dependency of those plugins, but
  -- declared here so we can configure it once.
  -- -------------------------------------------------------------------------
  {
    "nvim-tree/nvim-web-devicons",
    lazy = true,
    opts = {
      -- Use the colored Nerd Font glyphs (requires a Nerd Font in your
      -- terminal — install one from https://www.nerdfonts.com).
      color_icons = true,
      default = true,
    },
  },

  -- -------------------------------------------------------------------------
  -- Load before auto-session so restored tabs have owners. The session
  -- hooks call Scope's public API with the host's file and draft policies.
  -- Bufferline and the listed-buffer pickers follow Neovim's buflisted flag.
  {
    "abhi-k9/scope.nvim",
    cond = function()
      return not settings.boolean("sessions.global_buffers", false)
    end,
    lazy = false,
    config = function()
      require("scope").setup({})
      -- Register only when Scope loads. Global-buffer mode has no owners.
      vim.keymap.set("n", "<leader>bo", "<cmd>ScopeList!<cr>", { desc = "Tab and buffer overview" })
    end,
  },

  -- -------------------------------------------------------------------------
  -- lualine — the statusline at the bottom.
  -- -------------------------------------------------------------------------
  {
    "nvim-lualine/lualine.nvim",
    event = "VeryLazy",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    opts = function()
      -- A global bar spans every split. Drop secondary sections before
      -- Neovim truncates the filename and unsaved-change flag in the middle.
      local function full()
        return vim.o.columns >= 80
      end
      local function compact()
        return not full()
      end

      return {
        options = {
          icons_enabled = icons.enabled,
          -- "auto" derives the theme from the active colorscheme's
          -- highlight groups. This means changing flavours in
          -- colorscheme.lua (mocha → latte → frappe → …) or swapping to
          -- a different scheme entirely Just Works, where a hardcoded
          -- "catppuccin-mocha" would silently stay on the wrong palette.
          theme = "auto",
          globalstatus = true, -- single bar across all splits (laststatus=3)
          -- stylua: ignore start
          component_separators = { left = "│", right = "│" },
          section_separators   = { left = icons.misc.pl_left, right = icons.misc.pl_right },
          -- stylua: ignore end
        },
        sections = {
          lualine_a = { "mode" },
          -- Lualine puts Neovim's truncation point before section C.
          -- Let long branches give way before the filename and its flags.
          lualine_b = {},
          lualine_c = {
            { "branch", cond = full },
            {
              "diff",
              cond = full,
              symbols = icons.git,
              -- gitsigns already counts the hunks; without a source lualine
              -- runs its own `git diff` job on every BufEnter and write.
              source = function()
                local g = vim.b.gitsigns_status_dict
                if g then return { added = g.added, modified = g.changed, removed = g.removed } end
              end,
            },
            { "diagnostics", symbols = icons.diagnostics, cond = full },
            {
              "filetype",
              cond = full,
              icon_only = icons.enabled,
              separator = "",
              padding = { left = 1, right = 0 },
            },
            -- Neovim clips by display cells. Lualine's path shortener
            -- slices each directory by byte and can split UTF-8 characters.
            { "filename", path = 1, shorting_target = 0, cond = full },
            { "filename", path = 0, cond = compact },
          },
          lualine_x = {
            -- Redraws must never discover databases, build a matcher or load
            -- the plugin. The public component only reads enabled/name.
            {
              function()
                local scoper = package.loaded.scoper
                if type(scoper) == "table" and type(scoper.lualine) == "function" then
                  local label = scoper.lualine()
                  if not icons.enabled then return (label:gsub("^◎ ", "scope ")) end
                  return label
                end
                return ""
              end,
              cond = function()
                return vim.o.columns >= 100
              end,
              on_click = function()
                vim.schedule(function()
                  vim.cmd.ScoperShow()
                end)
              end,
            },
            -- macro recorder indicator — invaluable if you use macros.
            {
              function()
                return icons.misc.recording .. " " .. vim.fn.reg_recording()
              end,
              cond = function()
                return vim.fn.reg_recording() ~= ""
              end,
              color = function()
                return hl_fg("DiagnosticWarn")
              end,
            },
            -- This component tracks LspProgress per client. Reading
            -- vim.lsp.status() on redraw would consume pending messages.
            {
              "lsp_status",
              cond = full,
              icon = "",
              symbols = {
                spinner = settings.get("ui.reduced_motion", false) and { "." }
                  or not icons.enabled and { "-", "\\", "|", "/" }
                  or nil,
                done = icons.enabled and "✓" or "done",
              },
            },
            { "encoding", cond = full },
            { "fileformat", cond = full },
          },
          lualine_y = { { "progress", cond = full } },
          lualine_z = { "location" },
        },
        -- stylua: ignore start
        extensions = {
          "lazy", "mason", "toggleterm", "quickfix", "neo-tree", "nvim-dap-ui",
          { filetypes = { "trouble", "Trouble" }, sections = { lualine_a = { trouble_mode } } },
        },
        -- stylua: ignore end
      }
    end,
  },

  -- -------------------------------------------------------------------------
  -- bufferline — tabs at the top, one per open buffer.
  -- -------------------------------------------------------------------------
  {
    "abhi-k9/bufferline.nvim",
    commit = "16982e7fc06dbc7dc35550e88122ddf2e8420319",
    -- At startup, not VeryLazy: setup() registers the SessionLoadPost
    -- handlers that restore pins and buffer order. Auto-session restores the
    -- session in VimEnter, before VeryLazy.
    lazy = false,
    dependencies = { "nvim-tree/nvim-web-devicons" },
    keys = {
      -- Cycle buffers in the BUFFERLINE'S VISUAL ORDER (pinned first,
      -- custom sort) rather than buffer-number order, which also scrolls
      -- hidden tabs into view: bufferline always keeps the current buffer
      -- visible. Click a hidden count or use <leader>bs for the full list.
      -- <S-l> / <S-h> ARE `L` / `H`, so they replace Vim's
      -- "cursor to the bottom / top line of the window" motions.
      -- stylua: ignore start
      { "<S-l>",      "<cmd>BufferLineCycleNext<cr>",            desc = "Next buffer (scrolls bufferline)" },
      { "<S-h>",      "<cmd>BufferLineCyclePrev<cr>",            desc = "Previous buffer (scrolls bufferline)" },
      -- stylua: ignore end
      -- The right-click tab menu for the CURRENT buffer (pin, copy path,
      -- open in split, close, close others); j/k + <CR> or 1-8 to pick,
      -- q/<Esc> to dismiss.
      {
        "<leader>bm",
        function()
          require("config.buffer_menu")()
        end,
        desc = "Buffer tab menu (right-click menu)",
      },
      -- Pin a buffer so it sticks while you cycle through ephemeral ones.
      { "<leader>bp", "<cmd>BufferLineTogglePin<cr>", desc = "Pin buffer" },
      -- Inspect all pin states before closing anything and summarize skipped
      -- buffers once, even when a redraw is pending after a tab switch.
      {
        "<leader>bP",
        function()
          require("config.bufferline").close_unpinned()
        end,
        desc = "Close unpinned buffers",
      },
      -- Quick-pick by letter — much faster than cycling with Shift-l.
      -- stylua: ignore start
      { "<leader>bs", "<cmd>BufferLineSelect<cr>",               desc = "Select buffer by name (including off-screen)" },
      { "<leader>bj", "<cmd>BufferLinePick<cr>",                 desc = "Pick buffer" },
      { "<leader>bJ", "<cmd>BufferLinePickClose<cr>",            desc = "Pick buffer (close)" },
      -- stylua: ignore end
      -- Re-order tabs. (Move CURRENT buffer's position in the bufferline.)
      -- These replace Neovim's default [B / ]B (:bfirst / :blast); [b / ]b
      -- (:bprevious / :bnext) stay.
      -- stylua: ignore start
      { "[B",         "<cmd>BufferLineMovePrev<cr>",             desc = "Move buffer left" },
      { "]B",         "<cmd>BufferLineMoveNext<cr>",             desc = "Move buffer right" },
      -- stylua: ignore end
      -- Numeric jumps follow the strip order after grouping and sorting.
      -- <leader>0 jumps to the LAST buffer regardless of position
      -- (BufferLineGoToBuffer -1 is the documented "last" sentinel).
      -- stylua: ignore start
      { "<leader>1",  "<cmd>BufferLineGoToBuffer 1<cr>",         desc = "Buffer 1" },
      { "<leader>2",  "<cmd>BufferLineGoToBuffer 2<cr>",         desc = "Buffer 2" },
      { "<leader>3",  "<cmd>BufferLineGoToBuffer 3<cr>",         desc = "Buffer 3" },
      { "<leader>4",  "<cmd>BufferLineGoToBuffer 4<cr>",         desc = "Buffer 4" },
      { "<leader>5",  "<cmd>BufferLineGoToBuffer 5<cr>",         desc = "Buffer 5" },
      { "<leader>6",  "<cmd>BufferLineGoToBuffer 6<cr>",         desc = "Buffer 6" },
      { "<leader>7",  "<cmd>BufferLineGoToBuffer 7<cr>",         desc = "Buffer 7" },
      { "<leader>8",  "<cmd>BufferLineGoToBuffer 8<cr>",         desc = "Buffer 8" },
      { "<leader>9",  "<cmd>BufferLineGoToBuffer 9<cr>",         desc = "Buffer 9" },
      { "<leader>0",  "<cmd>BufferLineGoToBuffer -1<cr>",        desc = "Last buffer" },
      -- stylua: ignore end
    },
    opts = function()
      local buffers = require("config.bufferline")
      local sym = icons.diagnostics
      return {
        options = {
          show_buffer_icons = icons.enabled,
          mode = "buffers", -- "tabs" if you prefer tab-pages
          themable = true,
          diagnostics = "nvim_lsp",
          -- Keep selection and pin colors distinct from the severity badge.
          diagnostics_highlight_name = false,
          clickable_trunc_markers = true,
          diagnostics_cache = settings.get("ui.bufferline_diagnostic_cache", true),
          diagnostics_indicator = function(_, _, diag)
            -- The shared glyph table calls the warning severity "warn".
            local parts = {}
            -- stylua: ignore start
            if diag.error   then table.insert(parts, sym.error   .. diag.error)   end
            if diag.warning then table.insert(parts, sym.warn    .. diag.warning) end
            if diag.info    then table.insert(parts, sym.info    .. diag.info)    end
            if diag.hint    then table.insert(parts, sym.hint    .. diag.hint)    end
            -- stylua: ignore end
            return table.concat(parts, " ")
          end,
          numbers = function(opts)
            return opts.jump_position <= 9 and opts.raise(opts.jump_position) or ""
          end,
          -- Menu and keyboard closes both dispatch through close_command.
          open_buffer = buffers.open,
          left_mouse_command = buffers.open,
          right_mouse_command = function(buf, anchor)
            require("config.buffer_menu")(buf, anchor)
          end,
          close_command = buffers.close_buffer,
          show_buffer_close_icons = false,
          show_close_icon = false,
          separator_style = icons.enabled and "slant" or "thin",
          left_trunc_marker = not icons.enabled and "<" or nil,
          right_trunc_marker = not icons.enabled and ">" or nil,
          compact = true,
          always_show_bufferline = false, -- hide when only one buffer is open
          offsets = { -- shift bufferline when the file tree is open
            -- stylua: ignore start
            { filetype = "neo-tree",  text = "File Explorer", highlight = "Directory", text_align = "center" },
            -- stylua: ignore end
          },
        },
        -- catppuccin's bufferline theme (catppuccin has no bufferline
        -- integration switch); a function, so it follows flavour changes.
        highlights = bufferline_highlights,
      }
    end,
  },
}
