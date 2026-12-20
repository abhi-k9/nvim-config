-- Scope tracks which buffers belong to each tab. Bufferline displays
-- listed buffers along the top. Both load before session restoration.
-- Lualine draws the status line. The per-window path at the top of each
-- split comes from config.autocmds.editing.

local icons = require("config.icons")
local settings = require("config.settings")

local function bufferline_highlights()
  if not (vim.g.colors_name or ""):match("^catppuccin") then return {} end
  local ok, theme = pcall(require, "catppuccin.special.bufferline")
  return ok and theme.get_theme()() or {}
end

-- Use the active highlight group's foreground in Lualine.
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
  -- Configure the shared file icons once for all dependent plugins.
  -- -------------------------------------------------------------------------
  {
    "nvim-tree/nvim-web-devicons",
    lazy = true,
    opts = {
      -- The terminal needs a Nerd Font to display these icons.
      color_icons = true,
      default = true,
    },
  },

  -- -------------------------------------------------------------------------
  -- Load Scope before AutoSession restores tabs. The session hooks
  -- restore buffer membership through Scope's public API. Bufferline
  -- and the buffer pickers read the resulting buflisted flags.
  {
    "abhi-k9/scope.nvim",
    cond = function()
      return not settings.boolean("sessions.global_buffers", false)
    end,
    lazy = false,
    config = function()
      -- AutoSession applies the filtered map once, after recreating all tabs.
      -- Scope keeps omitted options on setup, so turn its own replay off.
      require("scope").setup({ restore_state = false })
      -- The tab overview exists only when Scope manages buffer membership.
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
          -- Derive colors from the active theme so changing palettes
          -- also updates the status line.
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
              -- Reuse Gitsigns counts to avoid another Git process on
              -- every buffer entry and write.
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
            -- Show the active recording register.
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
  -- Bufferline shows listed buffers in the tabline.
  -- -------------------------------------------------------------------------
  {
    "abhi-k9/bufferline.nvim",
    commit = "caa528c943c3b6321a65420da02daf70aab65385",
    -- Register the SessionLoadPost handlers for pins and buffer order
    -- before AutoSession restores a session during VimEnter.
    lazy = false,
    dependencies = { "nvim-tree/nvim-web-devicons" },
    keys = {
      -- L and H follow Bufferline's display order, including pinned
      -- buffers. They replace the built-in bottom and top screen motions.
      -- stylua: ignore start
      { "<S-l>",      "<cmd>BufferLineCycleNext<cr>",            desc = "Next buffer (scrolls bufferline)" },
      { "<S-h>",      "<cmd>BufferLineCyclePrev<cr>",            desc = "Previous buffer (scrolls bufferline)" },
      -- stylua: ignore end
      -- Open the same menu as a right-click, targeting the current buffer.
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
      -- Select by name, including buffers outside the visible strip.
      -- stylua: ignore start
      { "<leader>bs", "<cmd>BufferLineSelect<cr>",               desc = "Select buffer by name (including off-screen)" },
      { "<leader>bj", "<cmd>BufferLinePick<cr>",                 desc = "Pick buffer" },
      { "<leader>bJ", "<cmd>BufferLinePickClose<cr>",            desc = "Pick buffer (close)" },
      -- stylua: ignore end
      -- Move the current buffer along the strip. These keys replace
      -- :bfirst and :blast shortcuts. Use [b and ]b to cycle by number.
      -- stylua: ignore start
      { "[B",         "<cmd>BufferLineMovePrev<cr>",             desc = "Move buffer left" },
      { "]B",         "<cmd>BufferLineMoveNext<cr>",             desc = "Move buffer right" },
      -- stylua: ignore end
      -- Numeric jumps use the sorted strip order. Bufferline accepts
      -- -1 for the last buffer, mapped here to <leader>0.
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
        -- Read the Catppuccin palette again when the theme changes.
        highlights = bufferline_highlights,
      }
    end,
  },
}
