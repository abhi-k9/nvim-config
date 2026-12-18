-- Gitsigns handles changes in the current buffer. Diffview+ opens review
-- tabs for diffs, conflict resolution, worktrees and history. The commands
-- and mappings below delegate review state and path checks to config.git_review.

local icons = require("config.icons")

local function close_review()
  require("config.git_review").close()
end

-- Bind F1 to each context's own help callback so the panel always lists
-- the active layout's mappings, even if the user rebinds the g? shortcut.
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
  -- Diffview opens literal Git paths, but the adapter and :tcd can still
  -- change some names. Apply the same check to every key and double-click.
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
  for _, group in ipairs({ "diff1", "diff3", "diff4" }) do
    review.register_sides(defaults[group], keys[group])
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
  -- Gitsigns installs hunk mappings only in attached buffers.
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

        -- In a diff window, follow Neovim's own diff hunks. Elsewhere,
        -- follow the changes Gitsigns reports for this buffer.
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

        -- stage_hunk toggles the selected hunk or Visual range. Calling it
        -- again on staged changes unstages them.
        -- stylua: ignore start
        map({ "n", "x" }, "<leader>gs", ":Gitsigns stage_hunk<CR>",      "Stage hunk (toggle)")
        map({ "n", "x" }, "<leader>gr", ":Gitsigns reset_hunk<CR>",      "Reset hunk")
        map("n", "<leader>gS", gs.stage_buffer,                          "Stage buffer")
        map("n", "<leader>gR", gs.reset_buffer,                          "Reset buffer")
        map("n", "<leader>gp", gs.preview_hunk_inline,                   "Preview hunk")
        map("n", "<leader>gb", function() gs.blame_line({ full = true }) end, "Blame line")
        map("n", "<leader>gB", gs.toggle_current_line_blame,             "Toggle line blame")
        -- stylua: ignore end

        -- Select the current hunk as a text object.
        map({ "o", "x" }, "ih", ":<C-U>Gitsigns select_hunk<CR>", "Select hunk")
      end,
    },
  },

  -- -------------------------------------------------------------------------
  -- Diffview+ keeps the diffview module name. The main entry points are
  -- :DiffviewOpen for working changes and :DiffviewFileHistory % for the
  -- current file. See docs/workflows/git-review.md for the other workflows.
  -- -------------------------------------------------------------------------
  {
    "dlyongemallo/diffview-plus.nvim",
    -- Keep :Lazy update on the revision tested with our merge mappings,
    -- worktree row guards and session callbacks. Update the lock in tandem.
    commit = "76972ae7d095a7566839fc86261a619890c42521",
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
          worktree_overview_refreshed = review.worktrees,
        },
        large_file_threshold = 20000,
        enhanced_diff_hl = true, -- distinguish added and removed lines
        view = {
          winfixbuf = true,
          default = { winbar_info = true },
          file_history = { winbar_info = true },
          -- The initial layout shows OURS and THEIRS above the editable
          -- result. Cycle once to diff4_mixed to inspect the BASE pane.
          merge_tool = {
            layout = "diff3_mixed",
            disable_diagnostics = true, -- conflict markers can trigger syntax errors
          },
        },
        file_panel = {
          listing_style = "tree", -- group changed files by directory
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
