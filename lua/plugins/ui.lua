-- lua/plugins/ui.lua
--
-- The "chrome": statusline, bufferline, per-window filename, icons, and
-- LSP progress spinner. scope.nvim (unless global buffers are selected) and
-- bufferline load at startup for session restore; lualine loads on VeryLazy,
-- incline with the first file, fidget with the first LSP client.

local icons = require("config.icons")
local settings = require("config.settings")

local function bufferline_highlights()
  if not (vim.g.colors_name or ""):match("^catppuccin") then return {} end
  local ok, theme = pcall(require, "catppuccin.special.bufferline")
  return ok and theme.get_theme() or {}
end

-- fg of a highlight group as a lualine colour, so it follows the
-- colorscheme.
local function hl_fg(name)
  local fg = vim.api.nvim_get_hl(0, { name = name, link = false }).fg
  return fg and { fg = ("#%06x"):format(fg) } or nil
end

-- Preserve the end of a long filename, including its extension. Split on
-- character boundaries so a narrow menu never cuts through a UTF-8 sequence.
local function menu_title(prompt, width)
  if vim.fn.strdisplaywidth(prompt) + 2 <= width then return " " .. prompt .. " " end
  local chars = vim.fn.split(prompt, [[\zs]])
  local space = width - vim.fn.strdisplaywidth(" … ")
  local start = #chars + 1
  while start > 1 do
    space = space - vim.fn.strdisplaywidth(chars[start - 1])
    if space < 0 then break end
    start = start - 1
  end
  return " …" .. table.concat(chars, "", start) .. " "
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
          lualine_b = {
            "branch",
            {
              "diff",
              symbols = icons.git,
              -- gitsigns already counts the hunks; without a source lualine
              -- runs its own `git diff` job on every BufEnter and write.
              source = function()
                local g = vim.b.gitsigns_status_dict
                if g then return { added = g.added, modified = g.changed, removed = g.removed } end
              end,
            },
          },
          lualine_c = {
            { "diagnostics", symbols = icons.diagnostics },
            {
              "filetype",
              icon_only = icons.enabled,
              separator = "",
              padding = { left = 1, right = 0 },
            },
            { "filename", path = 1 }, -- relative path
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
            "encoding",
            "fileformat",
          },
          lualine_y = { "progress" },
          lualine_z = { "location" },
        },
        -- stylua: ignore start
        extensions = {
          "lazy", "mason", "trouble", "toggleterm", "quickfix",
          "neo-tree", "nvim-dap-ui", "fzf",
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
    commit = "f24204ca30b2a2179be2ec73530968eb788a6ddd",
    -- At startup, not VeryLazy: setup() registers the SessionLoadPost
    -- handlers that restore pins and buffer order. Auto-session restores the
    -- session in VimEnter, before VeryLazy.
    lazy = false,
    dependencies = { "nvim-tree/nvim-web-devicons" },
    keys = {
      -- Cycle buffers in the BUFFERLINE'S VISUAL ORDER (pinned first,
      -- custom sort) rather than buffer-number order, which also scrolls
      -- hidden tabs into view: bufferline always keeps the current buffer
      -- visible, so cycling IS the scroll. There is no view-only scroll,
      -- and the "N tabs hidden" markers at the strip's edges have no click
      -- handler. <S-l> / <S-h> ARE `L` / `H`, so they replace Vim's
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
          local menu = require("config.util").buffer_menu
          if menu then menu() end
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
      -- Mouse and keyboard invocations share one menu. Track both handles so
      -- cleanup can distinguish the original menu from a repurposed window.
      local current_menu_win, current_menu_buf

      -- `anchor` selects where the float opens: "mouse" (default, for
      -- right-click — the pointer is where the user's attention is) or
      -- "cursor" (for the <leader>bm keyboard entry point). getmousepos()
      -- is useless from the keyboard: it returns wherever the pointer
      -- last was — (0,0) if it never moved.
      local function show_menu(actions, prompt, anchor, target)
        -- Tear down any stale menu before opening a new one.
        if
          current_menu_win
          and vim.api.nvim_win_is_valid(current_menu_win)
          and vim.api.nvim_win_get_buf(current_menu_win) == current_menu_buf
        then
          pcall(vim.api.nvim_win_close, current_menu_win, true)
        end
        current_menu_win, current_menu_buf = nil, nil
        local source_win = vim.api.nvim_get_current_win()
        local source_tab = vim.api.nvim_get_current_tabpage()

        -- Reserve a cell on each side for the rounded border. Short
        -- screens scroll the actions, keeping all number keys available.
        prompt = vim.fn.strtrans(prompt)
        local width = math.max(28, vim.fn.strdisplaywidth(prompt) + 4)
        local lines = {}
        for i, item in ipairs(actions) do
          lines[i] = string.format("  %d. %s", i, item[1])
          width = math.max(width, vim.fn.strdisplaywidth(lines[i]) + 1)
        end
        local rows = vim.o.lines - vim.o.cmdheight
        local height = math.max(1, math.min(#lines, rows - 2))
        width = math.max(1, math.min(width, vim.o.columns - 2))

        local buf = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
        -- stylua: ignore start
        vim.bo[buf].modifiable = false
        vim.bo[buf].buftype    = "nofile"
        vim.bo[buf].bufhidden  = "wipe"
        -- stylua: ignore end

        -- Position at the point of attention: the actual mouse click for
        -- right-click invocations, the text cursor for keyboard ones.
        -- Both sources yield screen coordinates suitable for
        -- relative="editor" (screenrow()/screencol() describe the cursor
        -- in the same coordinate space getmousepos() uses for the
        -- pointer). Nudge the menu down by 1 row so it doesn't cover the
        -- row the user clicked / the cursor line.
        local row, col
        if anchor == "cursor" then
          row, col = vim.fn.screenrow(), vim.fn.screencol()
        else
          local mp = vim.fn.getmousepos()
          row, col = mp.screenrow, mp.screencol
        end
        -- Keep the menu on-screen: if it would overflow the bottom or
        -- right edge, flip / shift it.
        if row + height + 2 > rows then row = math.max(0, row - height - 2) end
        col = math.max(0, math.min(col, vim.o.columns - width - 2))

        local win = vim.api.nvim_open_win(buf, true, {
          -- stylua: ignore start
          relative   = "editor",
          row        = row,
          col        = col,
          width      = width,
          height     = height,
          style      = "minimal",
          title      = menu_title(prompt, width),
          title_pos  = "center",
          border     = "rounded",
          footer     = " q / Esc: close ",
          footer_pos = "right",
          -- stylua: ignore end
        })
        current_menu_win, current_menu_buf = win, buf
        -- stylua: ignore start
        vim.wo[win].wrap            = false
        vim.wo[win].cursorline      = true
        vim.wo[win].number          = false
        vim.wo[win].relativenumber  = false
        -- stylua: ignore end
        vim.api.nvim_win_set_cursor(win, { 1, 0 })

        local function close()
          if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
            vim.api.nvim_win_close(win, true)
          end
          if current_menu_win == win then
            current_menu_win, current_menu_buf = nil, nil
          end
        end
        local function pick(idx)
          close()
          if actions[idx] and actions[idx][2] then
            -- Schedule so the window is fully torn down before the
            -- action runs (some actions open new windows / pickers).
            vim.schedule(function()
              local function valid()
                return vim.api.nvim_buf_is_valid(target)
                  and vim.bo[target].buflisted
                  and vim.api.nvim_win_is_valid(source_win)
                  and vim.api.nvim_win_get_tabpage(source_win) == source_tab
                  and vim.api.nvim_get_current_tabpage() == source_tab
              end
              local ok, err = pcall(function()
                if valid() then vim.api.nvim_set_current_win(source_win) end
                -- Window-entry hooks can remove the target or change tabs too.
                if not valid() or vim.api.nvim_get_current_win() ~= source_win then
                  vim.notify(
                    "Buffer action cancelled: its buffer, window or tab changed",
                    vim.log.levels.INFO
                  )
                  return
                end
                actions[idx][2]()
              end)
              if not ok then
                vim.notify("Buffer action failed: " .. tostring(err), vim.log.levels.WARN)
              end
            end)
          end
        end

        -- 1..9 keys jump straight to that item.
        for i = 1, math.min(#actions, 9) do
          vim.keymap.set("n", tostring(i), function()
            pick(i)
          end, { buf = buf, nowait = true, silent = true, desc = actions[i][1] })
        end
        vim.keymap.set("n", "<CR>", function()
          pick(vim.api.nvim_win_get_cursor(win)[1])
        end, {
          buf = buf,
          nowait = true,
          silent = true,
          desc = "Run selected buffer action",
        })
        -- stylua: ignore start
        vim.keymap.set("n", "q",     close, { buf = buf, nowait = true, silent = true, desc = "Close buffer menu" })
        vim.keymap.set("n", "<Esc>", close, { buf = buf, nowait = true, silent = true, desc = "Close buffer menu" })
        -- stylua: ignore end

        -- Also close the menu if the user clicks anywhere outside it.
        vim.api.nvim_create_autocmd({ "BufLeave", "WinLeave" }, {
          buf = buf,
          once = true,
          callback = close,
        })
      end

      -- Shared "close one buffer" used by the menu's Close item AND by
      -- bufferline's close_command (<leader>bJ, BufferLineCloseOthers,
      -- BufferLineCloseLeft/Right). Routes through
      -- util.delete_buffer_keep_windows so these close paths share one set
      -- of rules: keep the window layout, never discard unsaved work, force
      -- terminals, and say why when a buffer stays open. The pinned fork
      -- also routes :BufferLineGroupClose through this callback.
      local function close_buffer(bufnum)
        local util = require("config.util")
        util.notify_undeleted(bufnum, util.delete_buffer_keep_windows(bufnum))
      end

      local function buffer_context_menu(bufnum, anchor)
        if not vim.api.nvim_buf_is_valid(bufnum) then
          vim.notify("This buffer is no longer available", vim.log.levels.INFO)
          return
        end
        local name = vim.api.nvim_buf_get_name(bufnum)
        local short = name ~= "" and vim.fn.fnamemodify(name, ":t") or "[No Name]"

        -- Copy when the queued action runs. A rename can make the menu title stale.
        local function copy_path(modifier)
          return function()
            local current_name = vim.api.nvim_buf_get_name(bufnum)
            if current_name == "" then
              vim.notify("This buffer has no filename to copy", vim.log.levels.INFO)
              return
            end
            local p = vim.fn.fnamemodify(current_name, modifier)
            vim.fn.setreg("+", p)
            vim.notify("Copied: " .. p, vim.log.levels.INFO)
          end
        end

        -- Right-clicking the tabline keeps the previous window focused.
        -- Run file actions from a normal window so they do not replace or
        -- split a focused neo-tree, terminal, help, or trouble panel. If no
        -- file window exists, use the current window.
        local function is_file_window(win)
          return vim.api.nvim_win_get_config(win).relative == ""
            and vim.bo[vim.api.nvim_win_get_buf(win)].buftype == ""
        end

        local function in_file_window(fn)
          local cur_win = vim.api.nvim_get_current_win()
          if not is_file_window(cur_win) then
            for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
              if is_file_window(w) then
                vim.api.nvim_set_current_win(w)
                break
              end
            end
          end
          fn()
        end

        local actions = {
          -- stylua: ignore start
          { "Open in vsplit",       function()
              in_file_window(function() vim.cmd("vertical sbuffer " .. bufnum) end)
            end },
          { "Open in hsplit",       function()
              in_file_window(function() vim.cmd("sbuffer " .. bufnum) end)
            end },
          { "Copy absolute path",   copy_path(":p") },
          { "Copy relative path",   copy_path(":.") },
          { "Copy filename",        copy_path(":t") },
          { "Toggle pin",           function()
              -- The public command reads the current buffer. Borrow the
              -- target's context without replacing a preview or firing its
              -- bufhidden=wipe policy in the user's window.
              vim.api.nvim_buf_call(bufnum, function() vim.cmd("BufferLineTogglePin") end)
            end },
          -- stylua: ignore end
          {
            "Close",
            function()
              -- Same routine as <leader>bd: dirty buffers are skipped
              -- BEFORE any window is touched; terminals take force.
              close_buffer(bufnum)
            end,
          },
          {
            "Close others",
            function()
              -- Switch a FILE window to `bufnum` first so
              -- BufferLineCloseOthers leaves the right buffer alive.
              -- Keep focus on the requested buffer afterward. Modified
              -- buffers among the others are preserved by close_command.
              in_file_window(function()
                vim.cmd("buffer " .. bufnum)
                vim.cmd("BufferLineCloseOthers")
              end)
            end,
          },
        }

        show_menu(actions, "Buffer: " .. short, anchor, bufnum)
      end

      -- Expose the menu to the keyboard (<leader>bm above) for the
      -- *current* buffer; bufferline itself calls buffer_context_menu on
      -- right-click. Registered on config.util because these functions are
      -- locals of this opts closure.
      require("config.util").buffer_menu = function()
        local cur = vim.api.nvim_get_current_buf()
        if not vim.bo[cur].buflisted then
          -- e.g. invoked from neo-tree, a terminal, or a help window —
          -- there's no bufferline tab for it, so the menu would act on a
          -- buffer the user can't see in the strip. Bail with a hint.
          vim.notify("No bufferline tab for this buffer", vim.log.levels.WARN)
          return
        end
        buffer_context_menu(cur, "cursor")
      end

      -- Label only positions with a numeric shortcut.
      local supers = { "¹", "²", "³", "⁴", "⁵", "⁶", "⁷", "⁸", "⁹" }

      return {
        options = {
          show_buffer_icons = icons.enabled,
          mode = "buffers", -- "tabs" if you prefer tab-pages
          themable = true,
          diagnostics = "nvim_lsp", -- show LSP error/warn counts on each tab
          diagnostics_cache = settings.get("ui.bufferline_diagnostic_cache", true),
          diagnostics_indicator = function(_, _, diag)
            -- bufferline passes a table with error/warning/info/hint counts;
            -- all four are shown, so an info-only buffer doesn't look clean.
            -- Shared glyphs (config/icons.lua); bufferline calls the WARN
            -- count "warning", hence the one-key adaptor.
            local base = icons.diagnostics
            local sym =
              { error = base.error, warning = base.warn, info = base.info, hint = base.hint }
            local parts = {}
            -- stylua: ignore start
            if diag.error   then table.insert(parts, sym.error   .. diag.error)   end
            if diag.warning then table.insert(parts, sym.warning .. diag.warning) end
            if diag.info    then table.insert(parts, sym.info    .. diag.info)    end
            if diag.hint    then table.insert(parts, sym.hint    .. diag.hint)    end
            -- stylua: ignore end
            return table.concat(parts, " ")
          end,
          numbers = function(opts)
            return supers[opts.jump_position] or ""
          end,
          -- Mouse behaviour. The defaults are surprising:
          --   left   = "buffer %d"      → switch to the buffer (sensible)
          --   middle = nil              → no-op  (sensible)
          --   right  = "bdelete! %d"    → CLOSE the buffer  ← hostile default
          --   close  = "bdelete! %d"    → close-icon click  (we hide the icon)
          -- We override right-click to open the context menu and leave
          -- middle disabled. Left-click keeps the default focus behaviour.
          -- stylua: ignore start
          left_mouse_command   = "buffer %d",
          middle_mouse_command = nil,
          right_mouse_command  = buffer_context_menu,
          -- stylua: ignore end
          -- BufferLinePickClose (<leader>bJ), the tab close button and the
          -- close-others/left/right commands route through close_command —
          -- the same close_buffer as the menu's "Close" (see above).
          close_command = close_buffer,
          show_buffer_close_icons = false,
          show_close_icon = false,
          separator_style = "slant",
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
        highlights = bufferline_highlights(),
      }
    end,
  },

  -- -------------------------------------------------------------------------
  -- incline — small floating filename in the top-right of each window.
  -- Makes split layouts much more navigable.
  -- -------------------------------------------------------------------------
  {
    "b0o/incline.nvim",
    event = { "BufReadPre", "BufNewFile" }, -- BufNewFile: `:e newfile` gets a label too
    dependencies = { "nvim-tree/nvim-web-devicons" },
    config = function()
      local devicons = icons.enabled and require("nvim-web-devicons") or nil
      require("incline").setup({
        window = {
          padding = 0,
          margin = { horizontal = 0 },
        },
        -- Per-window header content. Called every redraw, so keep it
        -- cheap: no syscalls, no plugin requires. We show the filetype's
        -- devicon (with its language-specific color), the filename, and
        -- a bullet in the error colour for unsaved changes.
        render = function(props)
          local filename = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(props.buf), ":t")
          if filename == "" then filename = "[No Name]" end
          local ft_icon, ft_color
          if devicons then
            ft_icon, ft_color = devicons.get_icon_color(filename)
          end
          local modified = vim.api.nvim_get_option_value("modified", { buf = props.buf })
          return {
            ft_icon and { " ", ft_icon, " ", guifg = ft_color } or "",
            " ",
            { filename, gui = modified and "bold,italic" or "bold" },
            modified and { icons.enabled and " ●" or " *", group = "DiagnosticError" } or "",
            " ",
          }
        end,
      })
    end,
  },

  -- -------------------------------------------------------------------------
  -- fidget — tiny LSP progress spinner in the corner ("indexing…",
  -- "rust-analyzer: building"). Invisible when nothing's happening,
  -- essential when something is — without it, you can't tell whether
  -- rust-analyzer is thinking or has hung.
  -- -------------------------------------------------------------------------
  {
    "j-hui/fidget.nvim",
    event = "LspAttach",
    opts = {
      progress = {
        display = {
          done_icon = icons.enabled and "✓" or "done",
          progress_icon = settings.get("ui.reduced_motion", false) and "." or nil,
        },
      },
      notification = {
        window = { winblend = 0 },
      },
    },
  },
}
