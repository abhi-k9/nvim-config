-- lua/plugins/finder.lua
--
-- Two fuzzy finders side-by-side. Pick a favorite over time; for now:
--   <leader>f...   → telescope (lua-native, hugely extensible)
--   <leader>F...   → fzf-lua   (uses real fzf binary, snappier on huge repos)
--
-- Telescope provides extension-based pickers; fzf-lua delegates matching to
-- fzf. Telescope can also use the optional native sorter below. Performance
-- depends on the workload and which native tools are installed.
-- Telescope substitutes environment variables in job or result paths. fzf-lua
-- uses Vim's expand(), which can also change wildcard paths and unset names.
-- Check the pinned backend's interpretation before giving it a literal root.
local function preserves_root(cwd, expanded, backend)
  local function key(path)
    path = vim.fs.normalize(path, { plain = true })
    return vim.fn.has("win32") == 1 and path:lower() or path
  end
  if expanded and key(cwd) == key(expanded) then return true end
  vim.notify(
    ("%s cannot preserve the literal search directory %q"):format(backend, cwd),
    vim.log.levels.WARN
  )
  return false
end

-- Keep one grep picker independently of Telescope's general picker history.
local last_grep
local function grep_context(opts)
  local scoper = package.loaded.scoper
  local scope = scoper and scoper.snapshot()
  return {
    project = require("config.settings").project_root(),
    cwd = opts.cwd,
    scope = scope and {
      root = scope.root,
      name = scope.scope,
      enabled = scope.enabled,
      revision = scope.revision,
    },
    hidden = opts.hidden,
    no_ignore = opts.no_ignore,
    follow = opts.follow,
    ignores = opts.file_ignore_patterns,
  }
end

local function resume_grep(context)
  if not last_grep or not vim.deep_equal(last_grep.context, context) then return false end
  local picker = last_grep.picker
  if not picker.cache_picker or not picker.cache_picker.is_cached then return false end

  local state = require("telescope.state")
  local history = state.get_global_key("cached_pickers") or {}
  local index
  for i, item in ipairs(history) do
    if item == picker then
      index = i
      break
    end
  end
  if not index then
    -- Another picker evicted our grep. Native resume removes this entry
    -- on close and reapplies the user's cache limit.
    table.insert(history, picker)
    state.set_global_key("cached_pickers", history)
    index = #history
  end
  require("telescope.builtin").resume({ cache_index = index })
  return true
end

local function telescope_search(method, kind, action)
  return function()
    local opts = require("config.search").telescope_options(kind, action == "include_ignored")
    if
      opts.cwd:find("%$[%w_]+")
      and not preserves_root(
        opts.cwd,
        require("telescope.utils").path_expand(opts.cwd),
        "Telescope"
      )
    then
      return
    end
    local builtin = require("telescope.builtin")
    if kind == "grep" then
      local context = grep_context(opts)
      if action == "resume" and resume_grep(context) then return end
      last_grep = nil
      opts.attach_mappings = function(prompt)
        last_grep = {
          context = context,
          picker = require("telescope.actions.state").get_current_picker(prompt),
        }
        return true
      end
    end
    builtin[method](opts)
  end
end

local function fzf_search(method, kind)
  return function()
    local opts = require("config.search").fzf_options(kind)
    if opts.cwd:find("[$*`?%[{]") then
      -- Backtick expressions are not literal arguments to expand().
      local expanded = not opts.cwd:find("`", 1, true) and require("fzf-lua.libuv").expand(opts.cwd)
      if not preserves_root(opts.cwd, expanded, "fzf-lua") then return end
    end
    require("fzf-lua")[method](opts)
  end
end

-- Keep native jumplist positions stable even when invalid buffers are skipped
-- or the user filters the results. Preserve native zero-based byte columns
-- for Telescope navigation; only the displayed column is one-based.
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

-- Telescope buffers-picker delete action (<C-d> / <M-d>). Drop only rows
-- whose buffers are gone; skipped/dirty ones stay listed.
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

-- fzf-lua ctrl-x for the buffers and tabs pickers (same shared helper).
local fzf_delete_buffers = {
  desc = "Close selected buffers (keep windows)",
  fn = function(selected, opts)
    local fzf_path = require("fzf-lua.path")
    local bufs = {}
    for _, sel in ipairs(selected) do
      bufs[#bufs + 1] = fzf_path.entry_to_file(sel, opts).bufnr
    end
    require("config.util").delete_buffers_from_picker(bufs)
  end,
  reload = true,
}

return {
  -- -------------------------------------------------------------------------
  -- telescope.nvim
  -- -------------------------------------------------------------------------
  {
    "nvim-telescope/telescope.nvim",
    cmd = "Telescope",
    dependencies = {
      { "abhi-k9/plenary.nvim", commit = "52af54a3ab32813f3b5cded59eaa61ceb3b3f234" },
      -- Optional native C sorter, built
      -- at install/update time. Rather than guess by OS, pick whichever build
      -- toolchain is available: normally `make` (cc on Unix, gcc on Windows),
      -- else fall back to `cmake` (needs CMake + a C toolchain,
      -- e.g. the MSVC Build Tools on Windows where `make` is usually absent).
      -- An explicit compiler path prefers CMake to preserve literal argv.
      -- Detected when the spec loads; if you install a tool later, restart
      -- Neovim so this re-evaluates, then :Lazy build telescope-fzf-native.nvim.
      {
        "nvim-telescope/telescope-fzf-native.nvim",
        build = require("config.tooling").native_sorter_build(),
      },
    },
    keys = {
      -- Files / text
      -- stylua: ignore start
      { "<leader>ff", telescope_search("find_files", "find"),                desc = "Find files" },
      { "<leader>fa", telescope_search("find_files", "find", "include_ignored"), desc = "Find files including ignored" },
      { "<leader>fg", telescope_search("live_grep", "grep"),                 desc = "Live grep" },
      { "<leader>fl", telescope_search("live_grep", "grep", "resume"),           desc = "Resume last Telescope grep" },
      { "<leader>fw", telescope_search("grep_string", "grep"),               desc = "Grep word under cursor" },
      { "<leader>fr", "<cmd>Telescope oldfiles<cr>",                  desc = "Recent files" },
      { "<leader>fb", "<cmd>Telescope buffers<cr>",                   desc = "Buffers (this tab)" },
      -- stylua: ignore end
      -- With scope.nvim, <leader>fb shows only the current tab's buffers.
      -- This reaches buffers across ALL tabs (scope's telescope extension
      -- is loaded on first use).
      {
        "<leader>fB",
        function()
          if require("config.settings").get("sessions.global_buffers", false) then
            require("telescope.builtin").buffers()
          else
            local ok, scope = pcall(require("telescope").load_extension, "scope")
            if not ok or type(scope) ~= "table" or type(scope.buffers) ~= "function" then
              vim.notify("Scope picker unavailable. Showing listed buffers.", vim.log.levels.WARN)
              return require("telescope.builtin").buffers()
            end
            -- The extension is a separate picker: explicitly share buffer
            -- actions/hints without replacing its cross-tab open behavior.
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
      -- Vim things
      -- stylua: ignore start
      { "<leader>fh", "<cmd>Telescope help_tags<cr>",                 desc = "Help tags" },
      { "<leader>fk", function() require("config.keymap_picker").open() end, desc = "Search keymaps by key or action" },
      { "<leader>fc", "<cmd>Telescope commands<cr>",                  desc = "Commands" },
      { "<leader>fm", "<cmd>Telescope marks<cr>",                     desc = "Marks" },
      { "<leader>fE", all_change_history,            desc = "Change history (loaded files)" },
      { "<leader>fC", change_history,                desc = "Change history (current file)" },
      { "<leader>fj", jump_history,                  desc = "Jump history" },
      { "<leader>f:", "<cmd>Telescope command_history<cr>",           desc = "Command history" },
      { "<leader>fR", "<cmd>Telescope registers<cr>",                 desc = "Registers" },
      -- stylua: ignore end
      -- LSP / diagnostics
      { "<leader>fs", "<cmd>Telescope lsp_document_symbols<cr>", desc = "Document symbols" },
      {
        "<leader>fS",
        "<cmd>Telescope lsp_dynamic_workspace_symbols<cr>",
        desc = "Workspace symbols",
      },
      { "<leader>fd", "<cmd>Telescope diagnostics<cr>", desc = "Diagnostics" },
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
          -- selection_caret drives the leading column on the SELECTED row.
          -- Telescope lays out every row assuming the caret occupies the
          -- same number of display CELLS as entry_prefix (2). When the
          -- caret is a multibyte Nerd-Font glyph, the cell width telescope
          -- computes (strdisplaywidth) can disagree with what the terminal
          -- actually renders for that glyph+font — and then the selected
          -- row's text shifts left/right by a cell relative to the others,
          -- and the drift smears as the cursor moves (you also see stray
          -- spaces / stacked multi markers). Using an ASCII caret of the
          -- same 2-cell width sidesteps the glyph-width ambiguity entirely
          -- and keeps every row aligned. entry_prefix and multi_icon are
          -- fixed explicitly here so the
          -- caret/prefix/icon set stays width-consistent (2 / 2 / 1 cells).
          --
          -- A replacement arrow should occupy one display cell before the
          -- trailing space. Return to ASCII if terminal/font widths disagree.
          -- stylua: ignore start
          selection_caret = "> ", -- 2 cells, cell-stable (ASCII)
          entry_prefix    = "  ", -- 2 cells
          multi_icon      = "+", -- 1 cell, replaces the caret's trailing space
          -- stylua: ignore end
          -- "smart" compares each displayed path with a growing history of
          -- paths, adding redraw latency even with the native sorter. Truncate
          -- to the available width without scanning other entries; matching
          -- and opening still use the original complete path.
          path_display = { "truncate" },
          -- "ascending" puts the prompt at the top and results below it,
          -- which matches fzf-lua's layout. The default "descending" feels
          -- inverted once you're used to terminal fuzzy finders.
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
              -- C-j / C-k for navigation are the dominant convention from
              -- vim/tmux/fzf — easier on the wrist than the default arrows.
              ["<C-j>"] = telescope_action(actions.move_selection_next, "Select next result"),
              ["<C-k>"] = telescope_action(
                actions.move_selection_previous,
                "Select previous result"
              ),
              -- `false` removes telescope's default <C-u> binding so the
              -- standard "clear prompt to cursor" works as in any other
              -- terminal-like input.
              ["<C-u>"] = false,
              -- Single-press exit. Telescope normally requires Esc-Esc
              -- because the first Esc puts you in its normal-mode picker;
              -- override to close immediately, which feels less surprising.
              ["<Esc>"] = telescope_action(actions.close, "Close picker"),
              -- Send all results to quickfix in one go, then open them
              -- (the list is also available to Trouble). Handy when a grep
              -- returns 100+ hits you want to walk through systematically.
              ["<C-q>"] = telescope_action(
                actions.send_to_qflist + actions.open_qflist,
                "Send results to the quickfix list and open it"
              ),

              -- <C-y> ("yank") copies a file entry's resolved path (or URI)
              -- to both the system clipboard and the unnamed register,
              -- and echoes it via vim.notify. Non-closing — you can keep
              -- navigating to peek at multiple paths.
              --
              -- Workaround for the buffers / git_files / git_status pickers
              -- where path_display is ignored and visible paths get truncated
              -- at the column edge. Press <C-y> on a row to see the full
              -- path; even if the notification is blocked by the picker UI,
              -- the path is in the clipboard, so you can close the picker
              -- and paste/view it.
              ["<C-y>"] = telescope_action(function(prompt_bufnr)
                local state = require("telescope.actions.state")
                local entry = state.get_selected_entry()
                if not entry then return end
                -- File/buffer entries can carry both an absolute `path` and
                -- a display-relative `filename`. Prefer the actual path;
                -- the picker's cwd can differ from the current window's.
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
          -- Default exclusions are deliberately minimal and replaceable via
          -- search.exclude_dirs or search.telescope.exclude_dirs. The fd /
          -- ripgrep binaries behind find_files and live_grep already
          -- respect .gitignore, so build output (dist/, build/, target/)
          -- is normally excluded at the source. Telescope matches these
          -- as UNANCHORED Lua patterns against the full path, so a
          -- "build/" pattern can also match a component ending in "build/",
          -- while "%.lock" hides Cargo.lock / flake.lock. The shared helper
          -- uses exact directory boundaries and both path separators.
          file_ignore_patterns = search.component_patterns(visibility.exclude_dirs),
        },
        pickers = {
          -- By default dotfiles are shown and .git/ is excluded at the source: with
          -- hidden=true fd/rg otherwise list every object under .git/ and
          -- file_ignore_patterns throws them away afterwards (tens of
          -- thousands of entries on a large repo). nil command = telescope's
          -- own default search when neither tool is installed.
          find_files = {
            hidden = visibility.hidden,
            no_ignore = not visibility.respect_gitignore,
            follow = visibility.follow_links,
            find_command = search.find_command(visibility, "find"),
          },
          buffers = {
            results_title = "F1: keys | Tab: mark | Ctrl-d: close",
            -- <Tab>/<S-Tab> multi-select, then <C-d> deletes every selected
            -- buffer (or the highlighted one). Dirty buffers are skipped
            -- and keep their windows; the picker stays open with the
            -- deleted rows removed. The logic is shared with fzf-lua's <C-x>
            -- (util.delete_buffers_from_picker). <M-d> is telescope's own
            -- default for the stock actions.delete_buffer, which closes
            -- every window showing the buffer (:h :bdelete) — it is bound to
            -- the same safe action so there is no layout-breaking variant.
            -- Passing descriptions explicitly also works for per-picker
            -- attachments (whose shorthand mappings discard opts.desc).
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
          -- telescope-fzf-native: C sorter built via make or cmake,
          -- whichever is on PATH (see the dependency spec above). Override
          -- the generic + file sorters to use it; smart_case matches
          -- case-insensitively until you type uppercase.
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
      -- The native sorter is a build artefact: when the make/cmake build
      -- failed, telescope still works with its Lua sorter.
      pcall(ts.load_extension, "fzf")
    end,
  },

  -- -------------------------------------------------------------------------
  -- fzf-lua — similar pickers with the external fzf matching engine.
  -- -------------------------------------------------------------------------
  {
    "ibhagwan/fzf-lua",
    init = function()
      require("config.selector").setup(require("config.settings").get("selector.provider", "fzf"))
    end,
    cmd = "FzfLua",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    keys = {
      -- stylua: ignore start
      { "<leader>Ff", fzf_search("files", "find"),          desc = "Files (fzf)" },
      { "<leader>Fg", fzf_search("live_grep", "grep"),      desc = "Live grep (fzf)" },
      { "<leader>Fw", fzf_search("grep_cword", "grep"),     desc = "Grep word under cursor (fzf)" },
      { "<leader>Fb", "<cmd>FzfLua buffers<cr>",        desc = "Buffers (fzf)" },
      { "<leader>Fr", "<cmd>FzfLua oldfiles<cr>",       desc = "Recent files (fzf)" },
      { "<leader>Fh", "<cmd>FzfLua help_tags<cr>",      desc = "Help (fzf)" },
      { "<leader>Fk", "<cmd>FzfLua keymaps<cr>",        desc = "Keymaps (fzf)" },
      -- stylua: ignore end
      { "<leader>Fd", "<cmd>FzfLua diagnostics_document<cr>", desc = "Diagnostics (fzf)" },
      { "<leader>Fs", "<cmd>FzfLua lsp_document_symbols<cr>", desc = "Document symbols (fzf)" },
    },
    opts = {
      "default-title", -- preset; sets sane defaults including a title bar
      -- Defaults applied to every picker that displays path entries
      -- (files, buffers, oldfiles, grep results, LSP locations, etc.).
      -- `formatter = "path.filename_first"` puts the filename at the
      -- left of each row with the directory shown in dim color after
      -- it, so the most-scanned part of the line is always visible
      -- regardless of how narrow the picker is. This is fzf-lua's
      -- built-in equivalent of the path display we couldn't get to
      -- stick on telescope's buffers picker. The other valid value is
      -- `"path.dirname_first"` for the inverse layout.
      defaults = {
        file_icons = require("config.settings").get("ui.icons", true),
        formatter = "path.filename_first",
      },
      winopts = {
        -- stylua: ignore start
        height = 0.85, -- 85% of editor height; large enough to be useful
        width  = 0.85,
        border = "rounded",
        -- stylua: ignore end
        -- Previewer choice. "builtin" uses Neovim's own buffer with
        -- treesitter highlighting where available, without requiring bat.
        -- The picker itself still needs fzf. A bat preview needs its binary
        -- on PATH; missing binaries produce an error in the preview pane.
        -- Switch to a bat preview if you
        -- install it (`scoop install bat` / `cargo install bat`).
        preview = { default = "builtin", border = "rounded" },
      },
      -- Buffers picker <C-x>: the same layout-safe delete as telescope's
      -- <C-d> (util.delete_buffers_from_picker) instead of the stock
      -- actions.buf_del, which closes every window showing the buffer.
      -- <Tab>/<S-Tab> mark entries; reload keeps the picker open with the
      -- deleted rows removed.
      buffers = { actions = { ["ctrl-x"] = fzf_delete_buffers } },
      -- :FzfLua tabs (buffers grouped by tab) has the same stock ctrl-x.
      tabs = { actions = { ["ctrl-x"] = fzf_delete_buffers } },
    },
  },
}
