-- lua/plugins/git.lua
--
-- Git integration. Two plugins that don't overlap:
--   * gitsigns.nvim – the gutter signs + inline hunk operations
--   * diffview+    – proper diff/merge UI for `:DiffviewOpen` (diffview-plus.nvim)

local icons = require("config.icons")

local function close_review()
  require("config.git_review").close()
end

-- Keep cb/cB as inspection help even when Diffview+ can safely choose
-- BASE from diff3 markers. Only an explicit hunk command should edit here.
local function base_help()
  vim.notify(
    "BASE can be absent from conflict markers. Cycle layouts with g<C-x> to inspect BASE. "
      .. "In the four-pane result, 1do obtains the BASE hunk.",
    vim.log.levels.WARN
  )
end

-- Reuse each native context's actual help action, including layout-specific
-- merge keys. Do not emulate g? (it could be rebound) or copy a manual.
local function review_keys()
  local keys = {}
  local defaults = require("diffview.config").defaults.keymaps
  local review = require("config.git_review")
  for group, mappings in pairs(defaults) do
    if type(mappings) == "table" then
      for _, mapping in ipairs(mappings) do
        if mapping[1] == "n" and mapping[2] == "g?" then
          keys[group] = {
            { "n", "<F1>", mapping[3], { desc = "Open the help panel" } },
          }
          break
        end
      end
    end
  end
  local actions = require("diffview.actions")
  -- Guard every activation key, including double-click. Keep the plugin's
  -- description, mode and normal dispatch for unambiguous rows.
  for _, mapping in ipairs(defaults.worktree_overview) do
    if mapping[3] == actions.worktree_overview_enter then
      table.insert(keys.worktree_overview, {
        mapping[1],
        mapping[2],
        review.enter_worktree,
        mapping[4],
      })
    end
  end
  local toggle = actions.toggle_files
  for _, group in ipairs({ "view", "file_panel", "file_history_panel" }) do
    keys[group] = keys[group] or {}
    -- Free the buffer prefix even in panels with nowait mappings.
    table.insert(keys[group], { "n", "<leader>b", false })
    table.insert(keys[group], { "n", "<leader>gt", toggle, { desc = "Toggle review panel" } })
  end
  for _, group in ipairs({ "file_panel", "file_history_panel", "worktree_overview" }) do
    table.insert(keys[group], { "n", "q", close_review, { desc = "Close review and return" } })
  end
  for _, group in ipairs({ "diff1", "diff3", "diff4", "file_panel" }) do
    local help = { desc = "How to inspect BASE safely" }
    if group ~= "file_panel" then
      review.register_sides(defaults[group], keys[group])
      table.insert(keys[group], { "n", "<leader>cb", base_help, help })
    end
    table.insert(keys[group], { "n", "<leader>cB", base_help, help })
  end
  return keys
end

-- Gitsigns clears its status and emits GitSignsUpdate on detach. Release
-- only mappings still owned by this attachment, including in hidden buffers.
local attached_maps = {}
local function clear_hunk_maps(buf)
  local owner = attached_maps[buf]
  attached_maps[buf] = nil
  owner.release()
end

return {
  -- -------------------------------------------------------------------------
  -- gitsigns — the most-used git plugin. Sign column markers, blame,
  -- stage/reset/preview hunks, etc.
  -- -------------------------------------------------------------------------
  {
    "lewis6991/gitsigns.nvim",
    event = { "BufReadPre", "BufNewFile" },
    config = function(_, opts)
      local group = vim.api.nvim_create_augroup("user_gitsigns_maps", { clear = true })
      vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "GitSignsUpdate",
        callback = function(event)
          local buf = event.data and event.data.buffer
          if buf and attached_maps[buf] and not vim.b[buf].gitsigns_status_dict then
            clear_hunk_maps(buf)
          end
        end,
      })
      vim.api.nvim_create_autocmd("BufUnload", {
        group = group,
        callback = function(event)
          if attached_maps[event.buf] then clear_hunk_maps(event.buf) end
        end,
      })
      require("gitsigns").setup(opts)
    end,
    opts = {
      signs = {
        -- stylua: ignore start
        add          = { text = "▎" },
        change       = { text = "▎" },
        delete       = { text = icons.misc.git_delete },
        topdelete    = { text = icons.misc.git_delete },
        changedelete = { text = "▎" },
        untracked    = { text = "▎" },
        -- stylua: ignore end
      },
      current_line_blame = false, -- toggle with the keymap below
      current_line_blame_opts = { delay = 500 },

      on_attach = function(buffer)
        local gs = package.loaded.gitsigns
        local owner = attached_maps[buffer]
          or require("config.mapping_owner").new(buffer, { prefix = "Git: " })
        attached_maps[buffer] = owner
        local map = owner.set

        -- Navigation between hunks. The function form respects diff-mode and
        -- uses the modern `nav_hunk("next" | "prev")` API; `next_hunk()` and
        -- `prev_hunk()` are deprecated.
        map("n", "]h", function()
          if vim.wo.diff then
            vim.cmd.normal({ vim.v.count1 .. "]c", bang = true })
          else
            gs.nav_hunk("next")
          end
        end, "Next hunk")
        map("n", "[h", function()
          if vim.wo.diff then
            vim.cmd.normal({ vim.v.count1 .. "[c", bang = true })
          else
            gs.nav_hunk("prev")
          end
        end, "Previous hunk")

        -- Stage / reset hunks. Works in both normal and visual mode.
        -- `stage_hunk` is itself a toggle on already-staged hunks, which
        -- replaces the deprecated `undo_stage_hunk`.
        -- stylua: ignore start
        map({ "n", "x" }, "<leader>gs", ":Gitsigns stage_hunk<CR>",      "Stage hunk (toggle)")
        map({ "n", "x" }, "<leader>gr", ":Gitsigns reset_hunk<CR>",      "Reset hunk")
        map("n", "<leader>gS", gs.stage_buffer,                          "Stage buffer")
        map("n", "<leader>gR", gs.reset_buffer,                          "Reset buffer")
        map("n", "<leader>gp", gs.preview_hunk_inline,                   "Preview hunk")
        map("n", "<leader>gb", function() gs.blame_line({ full = true }) end, "Blame line")
        map("n", "<leader>gB", gs.toggle_current_line_blame,             "Toggle line blame")
        -- stylua: ignore end

        -- Text object: `ih` selects the current hunk.
        map({ "o", "x" }, "ih", ":<C-U>Gitsigns select_hunk<CR>", "Select hunk")
      end,
    },
  },

  -- -------------------------------------------------------------------------
  -- diffview+ (dlyongemallo/diffview-plus.nvim) — full diff/merge UI. A
  -- fork of sindrets/diffview.nvim: same
  -- commands and `require("diffview")` module, plus multi-file selection,
  -- file history pinned to the working copy, the worktree overview and
  -- out-of-git file/dir diffs. `:DiffviewOpen` shows the working tree vs
  -- the index, `:DiffviewFileHistory %` the history of the current file.
  -- -------------------------------------------------------------------------
  {
    "dlyongemallo/diffview-plus.nvim",
    -- Keep :Lazy update on the revision tested with our merge mappings,
    -- worktree row guards and session callbacks. Update the lock in tandem.
    commit = "0b02a40451c9bf78ced0cba8298338a85bf19500",
    -- A restored virtual pane has a name but no contents. Load the native
    -- sidecar handler before SessionLoadPost, only for a Diffview buffer.
    event = "BufEnter diffview://*",
    cmd = {
      "DiffviewOpen",
      "DiffviewToggle",
      "DiffviewClose",
      "DiffviewToggleFiles",
      "DiffviewToggleRibbons",
      "DiffviewFocusFiles",
      "DiffviewFileHistory",
      "DiffviewRefresh",
      "DiffviewDiffFiles",
      "DiffviewDiffDirs",
      "DiffviewMergeFiles",
      "DiffviewWorktreeOverview",
      "DiffviewLog",
    },
    init = function()
      -- Validate paths before Lazy loads the provider, and capture Visual
      -- endpoints in the source buffer. The public API or command loads
      -- Diffview only when there is a valid request to dispatch.
      local function map(mode, lhs, desc, action)
        vim.keymap.set(mode, lhs, function()
          action(require("config.git_review"))
        end, { desc = desc })
      end
      -- stylua: ignore start
      map("n", "<leader>gd", "Toggle working tree diff",       function(r) r.toggle() end)
      map("n", "<leader>gh", "File history (current file)",    function(r) r.history(false, false) end)
      map("x", "<leader>gh", "File history (selected lines)",  function(r) r.history(false, true) end)
      map("n", "<leader>gl", "File history vs working copy",   function(r) r.history(true, false) end)
      map("n", "<leader>gH", "File history (repo)",            function(r) r.repo_history() end)
      map("n", "<leader>gf", "Compare file with revision",     function(r) r.compare(true) end)
      map("n", "<leader>gm", "Review HEAD from merge base",    function(r) r.compare(false) end)
      map("n", "<leader>gi", "Review staged vs HEAD",          function(r) r.staged() end)
      map("n", "<leader>gw", "Git worktrees overview",         function(r) r.overview() end)
      -- stylua: ignore end
      vim.keymap.set("n", "<leader>gD", close_review, { desc = "Close review and return" })
    end,
    opts = function()
      -- Lazy has sourced Diffview's plugin file and registered its listeners.
      require("config.session_review")()
      local review = require("config.git_review")
      return {
        keymaps = review_keys(),
        hooks = {
          view_opened = review.opened,
          worktree_overview_opened = review.overview_opened,
          worktree_overview_refreshed = review.worktrees,
        },
        large_file_threshold = 20000,
        enhanced_diff_hl = true, -- punchier highlighting for +/- lines
        view = {
          winfixbuf = true,
          default = { winbar_info = true },
          file_history = { winbar_info = true },
          -- Three-pane merge view: OURS and THEIRS above the editable result.
          -- Cycle once to diff4_mixed to see the actual BASE pane.
          merge_tool = {
            layout = "diff3_mixed",
            disable_diagnostics = true, -- LSP errors mid-conflict are noise
          },
        },
        file_panel = {
          listing_style = "tree", -- "list" is flatter; tree is easier to scan
          mark_placement = "sign_column",
          win_config = function()
            if vim.o.columns < 100 then
              return { position = "bottom", height = math.max(4, math.floor(vim.o.lines / 4)) }
            end
            return { position = "left", width = math.min(48, math.floor(vim.o.columns / 4)) }
          end,
        },
        file_history_panel = {
          -- Avoid an unbounded git rev-list --remotes to colour subjects.
          subject_highlight = "plain",
          win_config = function()
            return {
              position = "bottom",
              height = math.max(4, math.min(16, math.floor(vim.o.lines / 3))),
            }
          end,
        },
      }
    end,
  },
}
