-- Neo-tree provides three views here. <leader>e toggles the tree, <leader>E
-- reveals the current file, <leader>be switches between files and buffers,
-- and <leader>ge shows Git status. Press F1 in the tree for its current keys.
--
-- config.search supplies the initial visibility rules. config.scoper_explorer
-- adds optional markers and filtering just before Neo-tree setup.
local visibility = require("config.search").visibility("explorer", "find")
local icons = require("config.settings").get("ui.icons", true)

-- Neo-tree disables undo for generated rows, but NuiTree sets it back to
-- zero during construction. Zero still records the latest change, including
-- positions for every highlight added by repeated redraws. Restore -1 only
-- on the rendered tree. The user may be editing another buffer by now.
local function discard_render_history(state)
  local buf = state.bufnr
  if not buf or buf <= 0 or not vim.api.nvim_buf_is_loaded(buf) then return end
  local bo = vim.bo[buf]
  if bo.filetype == "neo-tree" and bo.buftype == "nofile" and bo.undolevels == 0 then
    bo.undolevels = -1
  end
end

-- Node IDs depend on the active source. Only copy a real path supplied
-- by that source, even when the displayed label looks like a filename.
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

-- In the buffers view, use the same close policy as <leader>bd. Switching
-- other windows to a replacement buffer first preserves their splits.
-- The helper skips unsaved files and stops jobs when closing terminals.
local function buffer_delete_keep_windows(state)
  local node = state.tree:get_node()
  local bufnr = node and node.extra and node.extra.bufnr
  if not (bufnr and vim.api.nvim_buf_is_valid(bufnr)) then return end
  local util = require("config.util")
  util.notify_undeleted(bufnr, util.delete_buffer_keep_windows(bufnr))
  require("neo-tree.sources.manager").refresh("buffers")
end

-- Read the visible tree on each toggle so a manual source change also
-- affects <leader>be. Keep the previous filesystem root when switching back.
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
    -- Focus the tree before switching sources. With position=current the
    -- command could otherwise replace the file in the active split.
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

-- A saved directory listing can hide files that AutoSession has already
-- restored. Prefer the window's alternate, then a listed file in this tab.
-- Do not open another file when the user restored a split layout.
local function replace_listing(buf, directory)
  local api = vim.api
  if
    api.nvim_get_current_buf() ~= buf
    or vim.bo[buf].filetype ~= "directory"
    or vim.bo[buf].modified
    or not require("config.session").only_sidebar()
    or vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ":p") ~= directory
  then
    return
  end
  local alternate = vim.fn.bufnr("#")
  local file
  if vim.v.this_session ~= "" then
    local util = require("config.util")
    for _, item in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
      if
        util.is_file_buffer(item.bufnr)
        and (item.loaded == 1 or vim.fn.filereadable(item.name) == 1)
      then
        file = item.bufnr
        if file == alternate then break end
      end
    end
  end
  if file then
    api.nvim_set_current_buf(file)
  else
    vim.cmd("keepalt enew")
  end
  -- Keep a directory opened separately in another tab intact.
  if api.nvim_buf_is_valid(buf) and #vim.fn.win_findbuf(buf) == 0 then
    vim.bo[buf].buflisted = false
  end
end

return {
  "nvim-neo-tree/neo-tree.nvim",
  -- The main branch provides quick jump (Ctrl-s), multi-select (Tab)
  -- and clear selection (Ctrl-;). Some terminals intercept the last key.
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
  -- Auto-open neo-tree for directory arguments such as `nvim .`.
  init = function()
    local group = vim.api.nvim_create_augroup("user_neotree_dir", { clear = true })
    if not require("config.settings").get("explorer.auto_open", true) then return end
    local starting = vim.v.vim_did_enter == 0
    local args = starting and vim.fn.argv() or {}
    local directory = #args == 1
      and vim.fn.isdirectory(args[1]) == 1
      and vim.fn.fnamemodify(args[1], ":p")
    local function open_directory(ev, f)
      local name = vim.api.nvim_buf_get_name(ev.buf)
      local win, tab = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_tabpage()
      vim.schedule(function()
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
          if directory and vim.api.nvim_get_current_win() == win then
            replace_listing(ev.buf, directory)
          end
        end)
        if not ok then
          vim.notify(
            "Explorer could not open this directory: " .. tostring(err),
            vim.log.levels.WARN
          )
        end
      end)
    end
    -- A startup session replaces the directory buffer. Honor the explicit
    -- directory launch after restoration without affecting later restores.
    if directory then
      local function arm_restore()
        return vim.api.nvim_create_autocmd("SessionLoadPost", {
          group = group,
          once = true,
          callback = function()
            -- Session files use :doautoall SessionLoadPost. Wait until it
            -- finishes visiting hidden buffers to identify the restored window.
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
        -- BufEnter can fire for a temporary buffer first. Leave the hook
        -- active until VimEnter checks the final buffer. After a config
        -- reload we get only BufEnter and can retire the hook immediately.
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
    -- With auto-close enabled, two WinClosed events can each schedule a
    -- split for the same unsaved file. Leave closing the last tree to the user.
    close_if_last_window = false,
    event_handlers = {
      { event = "after_render", handler = discard_render_history },
      { event = "after_render", handler = require("config.session").sidebar_rendered },
    },
    enable_diagnostics = true, -- show LSP errors/warnings on file rows
    enable_git_status = true,
    popup_border_style = "rounded",
    -- Set ui.icons to false for terminals without a Nerd Font.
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
          -- Gitsigns already marks additions alongside the file contents.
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
      width = 32, -- columns
      mappings = {
        -- Allow the leader key and use h/l to collapse or open nodes.
        ["<space>"] = "none", -- free <space> so leader still works in the tree
        ["l"] = "open",
        ["h"] = "close_node",
        ["<F1>"] = "show_help",
        ["g?"] = "show_help",

        -- Y copies the absolute path as text to the system clipboard. Use
        -- it when the terminal intercepts Ctrl-Shift-C. Lowercase y stages
        -- a file for Neo-tree's own paste command.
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
      -- Neovim 0.13 owns directory buffers. A delayed Neo-tree takeover
      -- can replace a file opened from the sidebar or Telescope after it.
      hijack_netrw_behavior = "disabled",
      -- H toggles all these filters, including names from exclude_dirs.
      -- The picker and explorer can each have their own visibility settings.
      filtered_items = {
        hide_dotfiles = not visibility.hidden,
        hide_gitignored = visibility.respect_gitignore,
        hide_by_name = visibility.exclude_dirs,
      },
      -- Keep the tree's cursor on the file you're currently editing.
      follow_current_file = { enabled = true },
      -- Refresh after external changes such as a branch switch.
      use_libuv_file_watcher = true,
    },
  },
}
