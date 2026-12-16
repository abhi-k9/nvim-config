-- Telescope supplies the file, text, buffer and history pickers.
-- config.search resolves directories and visibility. The filename-first
-- <leader>fv mappings have their own visibility settings and leave the
-- primary grep history available to <leader>fl.
--
-- Telescope expands environment variables in paths. Refuse a search if
-- expansion would redirect it to another directory.
local function preserves_root(cwd)
  if not cwd:find("%$[%w_]+") then return true end
  local expanded = require("telescope.utils").path_expand(cwd)
  local function key(path)
    path = vim.fs.normalize(path, { plain = true })
    return vim.fn.has("win32") == 1 and path:lower() or path
  end
  if expanded and key(cwd) == key(expanded) then return true end
  vim.notify(
    ("Telescope cannot preserve the literal search directory %q"):format(cwd),
    vim.log.levels.WARN
  )
  return false
end

local function telescope_search(method, kind, action)
  return function()
    local search = require("config.search")
    local snapshot = search.snapshot()
    local profile = action == "alternate" and "alternate" or "telescope"
    local opts = search.telescope_options(kind, action == "include_ignored", snapshot, profile)
    if not preserves_root(opts.cwd) then return end
    local builtin = require("telescope.builtin")
    if profile == "alternate" then
      -- Keep <leader>fl dedicated to the primary grep, even if the two
      -- profiles happen to have identical visibility settings.
      opts.path_display = { "filename_first" }
    elseif kind == "grep" then
      local prepare = require("config.grep_history")
      if prepare(opts, search.root_policy(kind, snapshot), action == "resume") then return end
    end
    builtin[method](opts)
  end
end

local function keymaps()
  require("config.keymap_picker").open()
end

-- Keep each jump's original index when a picker filters the list.
-- Neovim records zero-based byte columns. Add one only for display.
local function history_picker(jumps, title, results_title)
  local entries = {}
  for index = #jumps, 1, -1 do
    local jump = jumps[index]
    if
      jump.bufnr > 0
      and vim.api.nvim_buf_is_valid(jump.bufnr)
      and jump.lnum > 0
      and (
        not vim.api.nvim_buf_is_loaded(jump.bufnr)
        or jump.lnum <= vim.api.nvim_buf_line_count(jump.bufnr)
      )
    then
      local filename = vim.api.nvim_buf_get_name(jump.bufnr)
      local text = vim.api.nvim_buf_get_lines(jump.bufnr, jump.lnum - 1, jump.lnum, false)[1] or ""
      local path = filename ~= "" and vim.fn.fnamemodify(filename, ":.") or "[No Name]"
      local location = ("%s:%d:%d"):format(path, jump.lnum, jump.col + 1)
      entries[#entries + 1] = {
        value = jump,
        display = ("#%d  %s  %s"):format(jump.history_index or index, location, text),
        ordinal = location .. " " .. text,
        filename = filename,
        bufnr = jump.bufnr,
        lnum = jump.lnum,
        col = jump.col,
      }
    end
  end
  local config = require("telescope.config").values
  local opts = {
    wrap_results = true,
    layout_strategy = "vertical",
    layout_config = { width = 0.95, height = 0.9, preview_height = 0.35 },
  }
  require("telescope.pickers")
    .new(opts, {
      prompt_title = title,
      results_title = results_title or "History # (oldest = 1) | F1: keys",
      attach_mappings = function(prompt)
        local state = require("telescope.actions.state")
        require("telescope.actions.set").edit:replace_if(function()
          local entry = state.get_selected_entry()
          if not entry then return false end
          local picker = state.get_current_picker(prompt)
          local buf = entry.bufnr
          if not vim.api.nvim_buf_is_valid(buf) then return true end
          -- Jumplists can refer to unloaded files. Load only the chosen
          -- target, so a shortened file is checked before the picker closes.
          if not vim.api.nvim_buf_is_loaded(buf) then
            if
              vim.api.nvim_buf_get_name(buf) ~= entry.filename
              or vim.fn.filereadable(entry.filename) == 0
            then
              return true
            end
            local ok = pcall(vim.fn.bufload, buf)
            if not ok or not vim.api.nvim_buf_is_loaded(buf) then return true end
          end
          -- BufRead hooks can rename the selected file or close the origin.
          return not vim.api.nvim_win_is_valid(picker.original_win_id)
            or vim.api.nvim_buf_get_name(buf) ~= entry.filename
            or entry.lnum > vim.api.nvim_buf_line_count(buf)
        end, function()
          vim.notify("History location is no longer available", vim.log.levels.INFO)
        end)
        return true
      end,
      finder = require("telescope.finders").new_table({
        results = entries,
        entry_maker = function(entry)
          return entry
        end,
      }),
      sorter = config.generic_sorter(opts),
      previewer = config.qflist_previewer(opts),
    })
    :find()
end

local function jump_history()
  history_picker(vim.fn.getjumplist()[1], "Jump history")
end

local function change_history()
  -- Capture the source buffer before Telescope creates its prompt window.
  local buf = vim.api.nvim_get_current_buf()
  -- Vim returns a fresh list of change dictionaries for each call.
  local changes = vim.fn.getchangelist(buf)[1]
  for _, change in ipairs(changes) do
    change.bufnr = buf
  end
  history_picker(changes, "Change history (current file)")
end

local function all_change_history()
  local current = vim.api.nvim_get_current_buf()
  local buffers = vim.api.nvim_list_bufs()
  -- The picker reverses entries: put the current file last so it appears first.
  table.sort(buffers, function(a, b)
    if a == current then return false end
    if b == current then return true end
    return a < b
  end)
  local changes = {}
  for _, buf in ipairs(buffers) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buflisted and vim.bo[buf].buftype == "" then
      for index, change in ipairs(vim.fn.getchangelist(buf)[1]) do
        change.bufnr, change.history_index = buf, index
        changes[#changes + 1] = change
      end
    end
  end
  history_picker(
    changes,
    "Change history (loaded files)",
    "Per-file history # | No global time order | F1: keys"
  )
end

-- Native help reads these descriptions from the actual registered mappings.
local function telescope_action(fn, description)
  return { fn, type = "action", opts = { desc = description } }
end

-- After Ctrl-d or Alt-d, keep unsaved and skipped buffers in the list.
local function picker_delete_buffers(prompt_bufnr)
  local state = require("telescope.actions.state")
  local picker = state.get_current_picker(prompt_bufnr)
  local targets = picker:get_multi_selection()
  if #targets == 0 then
    local entry = state.get_selected_entry()
    if not entry then return end
    targets = { entry }
  end
  local bufs = {}
  for _, entry in ipairs(targets) do
    bufs[#bufs + 1] = entry.bufnr
  end
  require("config.util").delete_buffers_from_picker(bufs)
  -- Deleting a buffer can synchronously close the picker via user hooks.
  if not vim.api.nvim_buf_is_valid(prompt_bufnr) then return end
  picker:delete_selection(function(selection)
    -- Scope can show valid, unlisted buffers from other tabs. A skipped
    -- dirty row must remain visible there too; the helper wipes on success.
    return not vim.api.nvim_buf_is_valid(selection.bufnr)
  end)
end

return {
  -- -------------------------------------------------------------------------
  -- telescope.nvim
  -- -------------------------------------------------------------------------
  {
    "nvim-telescope/telescope.nvim",
    cmd = "Telescope",
    dependencies = {
      { "abhi-k9/plenary.nvim", commit = "8404d4fbc389a6d70f809dc5998b794b0bc227ab" },
      -- config.tooling selects Make or CMake for the optional C sorter when
      -- Lazy reads the spec. After installing a build tool, restart Neovim
      -- and run :Lazy build telescope-fzf-native.nvim.
      {
        "nvim-telescope/telescope-fzf-native.nvim",
        build = require("config.tooling").native_sorter_build(),
      },
    },
    keys = {
      -- Files / text
      -- stylua: ignore start
      { "<leader>ff", telescope_search("find_files", "find"),                    desc = "Find files" },
      { "<leader>fa", telescope_search("find_files", "find", "include_ignored"), desc = "Find files including ignored" },
      { "<leader>fg", telescope_search("live_grep", "grep"),                     desc = "Live grep" },
      { "<leader>fl", telescope_search("live_grep", "grep", "resume"),           desc = "Resume grep (fg or fw)" },
      { "<leader>fw", telescope_search("grep_string", "grep"),                   desc = "Grep word under cursor" },
      { "<leader>fvf", telescope_search("find_files", "find", "alternate"),      desc = "Find files (filename first)" },
      { "<leader>fvg", telescope_search("live_grep", "grep", "alternate"),       desc = "Live grep (filename first)" },
      { "<leader>fvw", telescope_search("grep_string", "grep", "alternate"),     desc = "Grep word under cursor (filename first)" },
      { "<leader>fr", "<cmd>Telescope oldfiles<cr>",                             desc = "Recent files" },
      { "<leader>fb", "<cmd>Telescope buffers<cr>",                              desc = "Buffers (this tab)" },
      -- stylua: ignore end
      -- With Scope enabled, <leader>fb sees only listed buffers in this
      -- tab. Load Scope's Telescope extension for the cross-tab picker.
      {
        "<leader>fB",
        function()
          if require("config.settings").boolean("sessions.global_buffers", false) then
            require("telescope.builtin").buffers()
          else
            local ok, scope = pcall(require("telescope").load_extension, "scope")
            if not ok or type(scope) ~= "table" or type(scope.buffers) ~= "function" then
              vim.notify("Scope picker unavailable. Showing listed buffers.", vim.log.levels.WARN)
              return require("telescope.builtin").buffers()
            end
            -- Reuse our buffer actions and help while letting Scope
            -- decide which tab to open.
            local buffers = require("telescope.config").pickers.buffers or {}
            scope.buffers({
              attach_mappings = buffers.attach_mappings,
              results_title = buffers.results_title,
            })
          end
        end,
        desc = "Buffers (all tabs)",
      },
      { "<leader>f/", "<cmd>Telescope current_buffer_fuzzy_find<cr>", desc = "Search in buffer" },
      -- Help, commands and editor history
      -- stylua: ignore start
      { "<leader>fh", "<cmd>Telescope help_tags<cr>",       desc = "Help tags" },
      { "<leader>fk", keymaps,                              desc = "Search keymaps by key or action" },
      { "<leader>fc", "<cmd>Telescope commands<cr>",        desc = "Commands" },
      { "<leader>fm", "<cmd>Telescope marks<cr>",           desc = "Marks" },
      { "<leader>fE", all_change_history,                   desc = "Change history (loaded files)" },
      { "<leader>fC", change_history,                       desc = "Change history (current file)" },
      { "<leader>fj", jump_history,                         desc = "Jump history" },
      { "<leader>f:", "<cmd>Telescope command_history<cr>", desc = "Command history" },
      { "<leader>fR", "<cmd>Telescope registers<cr>",       desc = "Registers" },
      -- stylua: ignore end
      -- LSP / diagnostics
      { "<leader>fs", "<cmd>Telescope lsp_document_symbols<cr>", desc = "Document symbols" },
      {
        "<leader>fS",
        "<cmd>Telescope lsp_dynamic_workspace_symbols<cr>",
        desc = "Workspace symbols",
      },
      { "<leader>fd", "<cmd>Telescope diagnostics<cr>", desc = "Diagnostics (workspace)" },
      {
        "<leader>fD",
        -- Pass numeric zero. A command-line string can select the whole workspace.
        function()
          require("telescope.builtin").diagnostics({ bufnr = 0 })
        end,
        desc = "Diagnostics (current buffer)",
      },
      -- Git
      { "<leader>fG", "<cmd>Telescope git_status<cr>", desc = "Git status" },
    },
    opts = function()
      local actions = require("telescope.actions")
      local search = require("config.search")
      local visibility = search.visibility("telescope", "find")
      local buffer_maps = {
        ["<C-d>"] = telescope_action(picker_delete_buffers, "Close buffers (keep windows)"),
        ["<M-d>"] = telescope_action(picker_delete_buffers, "Close buffers (keep windows)"),
        ["<Tab>"] = telescope_action(
          actions.toggle_selection + actions.move_selection_worse,
          "Mark buffer and next"
        ),
        ["<S-Tab>"] = telescope_action(
          actions.toggle_selection + actions.move_selection_better,
          "Mark buffer and previous"
        ),
      }
      return {
        defaults = {
          results_title = "Results (F1: keys)",
          disable_devicons = not require("config.settings").get("ui.icons", true),
          prompt_prefix = require("config.icons").misc.search .. " ",
          -- A selected row must occupy the same columns as its neighbors.
          -- Use ASCII for the caret because terminals disagree on the width
          -- of some font icons. The multi-select marker replaces one space.
          -- stylua: ignore start
          selection_caret = "> ", -- 2 cells, cell-stable (ASCII)
          entry_prefix    = "  ", -- 2 cells
          multi_icon      = "+", -- 1 cell, replaces the caret's trailing space
          -- stylua: ignore end
          -- Telescope's "smart" display compares each path with earlier
          -- entries during redraw. Truncation fits the available space
          -- while keeping the full path for matching and opening.
          path_display = { "truncate" },
          -- Put the prompt at the top with the best matches below it.
          sorting_strategy = "ascending",
          layout_config = {
            -- stylua: ignore start
            horizontal = { prompt_position = "top", preview_width = 0.55 },
            vertical   = { mirror = false },
            -- stylua: ignore end
          },
          mappings = {
            i = {
              ["<F1>"] = telescope_action(actions.which_key, "Show picker shortcuts"),
              ["<C-j>"] = telescope_action(actions.move_selection_next, "Select next result"),
              ["<C-k>"] = telescope_action(
                actions.move_selection_previous,
                "Select previous result"
              ),
              -- Remove Telescope's binding so Ctrl-u clears the prompt
              -- up to the cursor.
              ["<C-u>"] = false,
              -- Exit in one press, skipping the picker's Normal mode.
              ["<Esc>"] = telescope_action(actions.close, "Close picker"),
              ["<C-q>"] = telescope_action(
                actions.send_to_qflist + actions.open_qflist,
                "Send results to the quickfix list and open it"
              ),

              -- Copy the full path or URI even when the picker truncates
              -- the row. Leave the picker open to inspect other results.
              ["<C-y>"] = telescope_action(function(prompt_bufnr)
                local state = require("telescope.actions.state")
                local entry = state.get_selected_entry()
                if not entry then return end
                -- Prefer the absolute path. A relative filename belongs to
                -- the picker's directory, which can differ from the window's.
                local raw = entry.path or entry.filename
                if type(raw) ~= "string" or raw == "" or raw == "[No Name]" then return end
                local full = raw
                if not raw:match("^%a[%w+.-]*://") then
                  if vim.fn.isabsolutepath(raw) == 0 then
                    local picker = state.get_current_picker(prompt_bufnr)
                    full = vim.fs.joinpath(entry.cwd or picker.cwd or vim.fn.getcwd(), raw)
                  end
                  full = vim.fn.fnamemodify(full, ":p")
                end
                vim.fn.setreg("+", full)
                vim.fn.setreg('"', full)
                vim.notify(full, vim.log.levels.INFO, { title = "Yanked path" })
              end, "Copy full path"),
            },
            n = {
              ["<F1>"] = telescope_action(actions.which_key, "Show picker shortcuts"),
              ["g?"] = telescope_action(actions.which_key, "Show picker shortcuts"),
            },
          },
          -- Telescope matches Lua patterns anywhere in a path. Match whole
          -- directory names so excluding "build" still allows "rebuild".
          file_ignore_patterns = search.component_patterns(visibility.exclude_dirs),
        },
        pickers = {
          -- When available, fd or ripgrep skips excluded directories before
          -- walking them. A nil command leaves discovery to Telescope.
          find_files = {
            hidden = visibility.hidden,
            no_ignore = not visibility.respect_gitignore,
            follow = visibility.follow_links,
            find_command = search.find_command(visibility, "find"),
          },
          buffers = {
            results_title = "F1: keys | Tab: mark | Ctrl-d: close",
            -- Route both deletion keys through the same split-preserving
            -- action. Pass descriptions explicitly so picker help includes
            -- these local bindings.
            attach_mappings = function(_, map)
              for _, mode in ipairs({ "i", "n" }) do
                for lhs, action in pairs(buffer_maps) do
                  map(mode, lhs, action[1], action.opts)
                end
              end
              return true
            end,
          },
        },
        extensions = {
          -- Use the native sorter for both files and generic lists.
          -- Smart case ignores case until the query contains uppercase.
          fzf = {
            fuzzy = true,
            override_generic_sorter = true,
            override_file_sorter = true,
            case_mode = "smart_case",
          },
        },
      }
    end,
    config = function(_, opts)
      local ts = require("telescope")
      ts.setup(opts)
      -- If the native build failed, Telescope can still use its Lua sorter.
      pcall(ts.load_extension, "fzf")
    end,
  },
}
