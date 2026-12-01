-- lua/plugins/explorer.lua
--
-- neo-tree.nvim — file explorer in a side panel (or float).
-- Press <leader>e to toggle. Inside the tree:
--   a   = add file (end with `/` to make a dir)     d = delete   r = rename
--   y/x/p = COPY/cut/paste FILES via neo-tree's OWN clipboard (y, then
--           navigate to a dir, then p duplicates the file). This is NOT
--           the system clipboard or a register — you can't paste it into
--           a buffer; <C-r> clears it. To copy a path as TEXT, use Y.
--   Y / <C-S-c> = copy the node's absolute path to the "+" register
--           (custom; mapped below). <C-S-c> is usually swallowed by the
--           terminal's own copy shortcut, so Y is the dependable one.
--   / = fuzzy-filter visible items     D = fuzzy-find directories
--   H = toggle hidden files            <CR>/l = open       h = close node
--   s/S = open in vsplit/split         P = toggle floating preview
--   <C-s> = quick-jump (labels each node; type a label to jump+open/toggle)
--   <Tab> = multi-select toggle        <C-;> = clear selection
--   ? / g? / <F1> = full keymap help
-- (<C-s> quick-jump and <Tab>/<C-;> select are neo-tree defaults that only
-- exist on branch="main", set below. Many terminals don't transmit <C-;>.)
--
-- We also map <leader>E to "reveal current file in tree", which is the
-- single most-used shortcut once you have many buffers open.

-- Copy the absolute path of the node under the cursor to the system
-- clipboard ("+") as plain TEXT. This is deliberately different from
-- neo-tree's `y` (copy_to_clipboard), which stages a FILE-copy in
-- neo-tree's OWN in-memory clipboard for a later `p` and never touches
-- the OS clipboard or any register. Bound to <C-S-c> and Y in
-- window.mappings below. Neo-tree stores the filesystem path separately
-- from its source-specific node ID.
local visibility = require("config.search").visibility("explorer", "find")
local icons = require("config.settings").get("ui.icons", true)

local function copy_node_path(state)
  local node = state.tree:get_node()
  if not node then return end
  local path = node.path
  if type(path) ~= "string" or vim.fn.isabsolutepath(path) == 0 then
    vim.notify("This explorer row has no filesystem path", vim.log.levels.INFO)
    return
  end
  vim.fn.setreg("+", path)
  vim.notify("Copied path: " .. path, vim.log.levels.INFO)
end

-- Buffers view `d` / `bd`. neo-tree's stock buffer_delete calls
-- nvim_buf_delete directly: that closes every window showing the buffer
-- (:h :bdelete) and, on a modified buffer, throws E89 out of the mapping.
-- Route it through the same helper as <leader>bd, bufferline and both
-- fuzzy-finder pickers: layout kept, dirty buffers skipped with a
-- message, terminals forced.
local function buffer_delete_keep_windows(state)
  local node = state.tree:get_node()
  local bufnr = node and node.extra and node.extra.bufnr
  if not (bufnr and vim.api.nvim_buf_is_valid(bufnr)) then return end
  local util = require("config.util")
  util.notify_undeleted(bufnr, util.delete_buffer_keep_windows(bufnr))
  require("neo-tree.sources.manager").refresh("buffers")
end

-- Derive the next view from Neo-tree's visible state, never a second toggle
-- flag. Returning to filesystem leaves its remembered root untouched.
local function toggle_buffers_view()
  local available, command = pcall(require, "neo-tree.command")
  if not available then
    vim.notify("Neo-tree is unavailable; check :Lazy for installation errors.", vim.log.levels.WARN)
    return
  end
  local ok, err = pcall(function()
    local manager = require("neo-tree.sources.manager")
    local state = manager.get_state_for_window()
    if not state then
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local candidate = manager.get_state_for_window(win)
        if candidate and (not state or candidate.name == "buffers") then state = candidate end
        if state and state.name == "buffers" then break end
      end
    end
    local args = {
      action = "focus",
      source = state and state.name == "buffers" and "filesystem" or "buffers",
      -- Do not reveal an unrelated current file and change the tree's root.
      reveal = false,
      position = state and state.current_position or nil,
    }
    -- Focusing first also prevents position=current from replacing the editor;
    -- Neo-tree can reuse an existing source window without focusing it itself.
    if state and state.winid ~= vim.api.nvim_get_current_win() then
      local win = state.winid
      local buf = vim.api.nvim_win_get_buf(win)
      vim.api.nvim_set_current_win(win)
      -- WinEnter hooks can redirect focus or replace the tree with a file.
      if vim.api.nvim_get_current_win() ~= win or vim.api.nvim_win_get_buf(win) ~= buf then
        vim.notify("Explorer switch cancelled because the tree window changed", vim.log.levels.INFO)
        return
      end
    end
    command.execute(args)
  end)
  if not ok then
    vim.notify("Explorer source switch failed: " .. tostring(err), vim.log.levels.WARN)
  end
end

return {
  "nvim-neo-tree/neo-tree.nvim",
  -- `main`, NOT `v3.x`: the quick_jump / select / clear_selection commands
  -- behind the default <C-s> / <Tab> / <C-;> keys only exist on neo-tree's
  -- main branch (v3.x predates them). main is the active DEVELOPMENT
  -- branch — less frozen than v3.x — so if a regression appears, pin back
  -- to `branch = "v3.x"` and lose those three keys. After changing this
  -- line, run :Lazy sync to re-checkout the branch (a plain restart won't
  -- switch it).
  branch = "main",
  cmd = "Neotree",
  dependencies = {
    "abhi-k9/plenary.nvim",
    "nvim-tree/nvim-web-devicons",
    "MunifTanjim/nui.nvim", -- UI primitives required by neo-tree
  },
  keys = {
    -- stylua: ignore start
    { "<leader>e", "<cmd>Neotree toggle<cr>",            desc = "Explorer toggle" },
    { "<leader>E", "<cmd>Neotree reveal<cr>",            desc = "Explorer reveal current file" },
    { "<leader>fe", "<cmd>Neotree focus<cr>",            desc = "Explorer focus" },
    { "<leader>ge", "<cmd>Neotree git_status<cr>",       desc = "Explorer: git status" },
    { "<leader>be", toggle_buffers_view,                desc = "Explorer: buffers / files" },
    -- stylua: ignore end
  },
  -- Auto-open neo-tree if Neovim is launched with a directory argument
  -- (e.g. `nvim .`). Without this, you'd get an empty buffer instead.
  init = function()
    local group = vim.api.nvim_create_augroup("user_neotree_dir", { clear = true })
    if not require("config.settings").get("explorer.auto_open", true) then return end
    local function open_directory(ev, f)
      local name = vim.api.nvim_buf_get_name(ev.buf)
      local win, tab = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_tabpage()
      vim.schedule(function() -- ← defer until the event loop is idle
        -- A startup command or another callback may already have opened
        -- a file, closed this window or moved focus to another split.
        if
          vim.api.nvim_get_current_win() ~= win
          or vim.api.nvim_get_current_tabpage() ~= tab
          or vim.api.nvim_win_get_buf(win) ~= ev.buf
          or vim.api.nvim_buf_get_name(ev.buf) ~= name
          or not require("config.settings").get("explorer.auto_open", true)
        then
          return
        end
        local ok, err = pcall(function()
          require("neo-tree.command").execute({
            action = "show",
            source = "filesystem",
            position = "left",
            dir = f,
          })
        end)
        if not ok then
          vim.notify(
            "Explorer could not open this directory: " .. tostring(err),
            vim.log.levels.WARN
          )
        end
      end)
    end
    local starting = vim.v.vim_did_enter == 0
    -- A startup session replaces the directory buffer. Honor the explicit
    -- directory launch after restoration without affecting later restores.
    local args = starting and vim.fn.argv() or {}
    if #args == 1 and vim.fn.isdirectory(args[1]) == 1 then
      local directory = vim.fn.fnamemodify(args[1], ":p")
      local function arm_restore()
        return vim.api.nvim_create_autocmd("SessionLoadPost", {
          group = group,
          once = true,
          callback = function()
            -- Session files use :doautoall SessionLoadPost: the current buffer
            -- here can be a temporary hidden-buffer context. Capture the final
            -- restored window/buffer only after that iteration has finished.
            local tab = vim.api.nvim_get_current_tabpage()
            vim.schedule(function()
              if vim.api.nvim_get_current_tabpage() ~= tab then return end
              open_directory({ buf = vim.api.nvim_get_current_buf() }, directory)
            end)
          end,
        })
      end
      local restore = arm_restore()
      vim.api.nvim_create_autocmd("VimEnter", {
        group = group,
        once = true,
        callback = function()
          -- Auto-session schedules its deferred startup restore from the Lazy
          -- window's WinClosed event. Listen only for that event-loop turn.
          local view = package.loaded["lazy.view"]
          local session = package.loaded["auto-session.config"]
          if
            session
            and session.enabled
            and session.auto_restore
            and session.lazy_support
            and view
            and type(view.visible) == "function"
            and view.visible()
            and view.view
            and view.view.win
          then
            vim.api.nvim_create_autocmd("WinClosed", {
              group = group,
              once = true,
              pattern = tostring(view.view.win),
              callback = function()
                local delayed = arm_restore()
                -- Either WinClosed handler can run first.
                vim.schedule(function()
                  vim.schedule(function()
                    pcall(vim.api.nvim_del_autocmd, delayed)
                  end)
                end)
              end,
            })
          end
          -- Let all synchronous VimEnter session handlers finish first.
          vim.schedule(function()
            pcall(vim.api.nvim_del_autocmd, restore)
          end)
        end,
      })
    end
    vim.api.nvim_create_autocmd({ "BufEnter", "VimEnter" }, {
      group = group,
      desc = "Open neo-tree when nvim is launched on a directory",
      callback = function(ev)
        -- Startup can enter a temporary buffer before the directory argument.
        -- Do not consume the hook on that event; VimEnter checks the final
        -- buffer as well, then retires the hook. Reloads inspect one entry
        -- without consulting stale startup argv.
        local f = vim.api.nvim_buf_get_name(ev.buf)
        if f ~= "" and vim.fn.isdirectory(f) == 1 then
          open_directory(ev, f)
          vim.api.nvim_del_autocmd(ev.id) -- retire both events after scheduling once
          return
        end
        if not starting or ev.event == "VimEnter" then vim.api.nvim_del_autocmd(ev.id) end
      end,
    })
  end,
  config = function(_, opts)
    local markers = require("config.settings").get("explorer.scope_markers", false)
    local filter = require("config.settings").get("explorer.scope_filter", false)
    require("config.scoper_explorer").configure(opts, markers, filter)
    require("neo-tree").setup(opts)
  end,
  opts = {
    -- Off (neo-tree's default, pinned for visibility), deliberately ("quit
    -- nvim when neo-tree is the last window standing"). Its upstream
    -- implementation has a race that produces a broken layout:
    --
    --   neo-tree implements it as a WinClosed autocmd (plugin/neo-tree.lua)
    --   that, when the tree is the last pane and a modified buffer exists,
    --   SCHEDULES "warn + vsplit + show the modified buffer". Two flaws:
    --   (1) it fires for every WinClosed, including floating windows, and
    --   (2) the scheduled callback never re-checks the layout — it splits
    --   whatever window is current when it finally runs.
    --
    --   incline.nvim (ui.lua) tears down its floating winbar with a
    --   debounced nvim_win_close after the file window closes — a SECOND
    --   WinClosed. If that lands while the tree is still the only pane
    --   (timing-dependent; more likely under load), the handler schedules
    --   a second pass, which splits the just-reopened file window:
    --   you end up with [tree | file | file], the same modified buffer
    --   twice, and two "Cannot close because one of the files is
    --   modified" warnings. Reproduced end-to-end on nvim 0.12.2 with
    --   this config; the trigger is ":q on the last file window while
    --   any modified buffer exists" (classically: a readonly buffer you
    --   forced edits into).
    --
    -- Trade-off accepted: :q on the last file window now leaves neo-tree
    -- open as the sole window — quit with :q again (or :qa). What we keep:
    -- no surprise triple-split, and no surprise nvim-exit when a buffer
    -- drop leaves the tree last (<leader>bd never did that anyway; see
    -- smart_bdelete in lua/config/keymaps.lua). If the upstream handler
    -- gains re-validation, this can go back to true.
    close_if_last_window = false,
    enable_diagnostics = true, -- show LSP errors/warnings on file rows
    enable_git_status = true,
    popup_border_style = "rounded",
    -- Visual tweaks. Symbols are Nerd Font glyphs — they render as boxes if
    -- you don't have a Nerd Font set in your terminal.
    default_component_configs = {
      icon = icons and {} or {
        provider = false,
        default = "*",
        folder_closed = "+",
        folder_open = "-",
        folder_empty = "+",
        folder_empty_open = "-",
        selected = "[x]",
      },
      indent = { with_markers = icons, with_expanders = icons },
      modified = { symbol = icons and "●" or "*" },
      diagnostics = icons and {}
        or { symbols = { error = "E", warn = "W", info = "I", hint = "H" } },
      git_status = {
        symbols = icons and {
          -- gitsigns already shows +/-/~ in the buffer's sign column, so
          -- we leave neo-tree's `added` blank to avoid duplication. The
          -- other symbols keep neo-tree's defaults.
          added = "",
        } or {
          added = "",
          deleted = "-",
          modified = "~",
          renamed = "R",
          untracked = "?",
          ignored = "!",
          unstaged = "*",
          staged = "+",
          conflict = "!",
        },
      },
    },
    window = {
      width = 32, -- columns; 32 is a comfortable default
      mappings = {
        -- A handful of muscle-memory overrides for h/j/k/l navigation.
        -- neo-tree's defaults work fine if you remove these.
        ["<space>"] = "none", -- free <space> so leader still works in the tree
        ["l"] = "open",
        ["h"] = "close_node",
        ["<F1>"] = "show_help",
        ["g?"] = "show_help",

        -- ---- copy path-as-text (custom; branch-independent) ----
        -- <C-S-c> follows the Windows "copy path" convention; Y is a
        -- reliable fallback. TERMINAL CAVEAT: most terminals (Windows
        -- Terminal included) grab Ctrl+Shift+C as their OWN copy shortcut
        -- and never pass it to Neovim, so <C-S-c> usually only fires in GUI
        -- builds (neovide). Y works everywhere.
        -- stylua: ignore start
        ["<C-S-c>"] = { copy_node_path, desc = "Copy absolute path to clipboard" },
        ["Y"]       = { copy_node_path, desc = "Copy absolute path to clipboard" },
        -- stylua: ignore end
      },
    },
    buffers = {
      window = {
        mappings = {
          -- stylua: ignore start
          ["d"]  = { buffer_delete_keep_windows, desc = "Close buffer and keep windows" },
          ["bd"] = { buffer_delete_keep_windows, desc = "Close buffer and keep windows" },
          -- stylua: ignore end
        },
      },
    },
    filesystem = {
      -- Show dotfiles and gitignored files by default; press `H` inside
      -- the tree to toggle hidden-file visibility on/off. Filtering a
      -- few noisy names (.DS_Store, thumbs.db, node_modules by default)
      -- keeps the tree readable in JS projects without affecting fuzzy
      -- finding (each backend has its own visibility policy). These are
      -- hide_by_name filters, not permanent never_show exclusions.
      filtered_items = {
        hide_dotfiles = not visibility.hidden,
        hide_gitignored = visibility.respect_gitignore,
        hide_by_name = visibility.exclude_dirs,
      },
      -- Keep the tree's cursor on the file you're currently editing.
      follow_current_file = { enabled = true },
      -- Use libuv's filesystem watcher so external file changes
      -- (e.g. `git checkout` from a terminal) refresh the tree in real
      -- time, without a manual `r`.
      use_libuv_file_watcher = true,
    },
  },
}
