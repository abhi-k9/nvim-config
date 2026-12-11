-- lua/plugins/git.lua
--
-- Git integration. Two plugins that don't overlap:
--   * gitsigns.nvim – the gutter signs + inline hunk operations
--   * diffview+    – proper diff/merge UI for `:DiffviewOpen` (diffview-plus.nvim)

local icons = require("config.icons")

-- Reuse each native context's actual help action, including layout-specific
-- merge keys. Do not emulate g? (it could be rebound) or copy a manual.
local function diffview_help_keys()
  local keys = {}
  for group, mappings in pairs(require("diffview.config").defaults.keymaps) do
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
  return keys
end

local function current_file_history(pin_local, selection)
  local name = vim.api.nvim_buf_get_name(0)
  if not require("config.util").is_file_buffer(0) or name:match("^%a[%w+.-]+://") then
    vim.notify("Current-file history requires an ordinary named file buffer", vim.log.levels.WARN)
    return
  end
  -- Diffview's adapters accept pathspecs and normalize separators. There is
  -- no backend-independent literal-path mode; do not silently show another
  -- file's history. Raw commands and repository history keep their full API.
  local path = vim.fn.has("win32") == 1 and name:gsub("\\", "/") or name
  if
    path:find("[%*%?%[]")
    or path:find("/:", 1, true)
    or path:match("^:")
    or (vim.fn.has("win32") == 0 and path:find("\\", 1, true))
  then
    vim.notify(
      "Current-file Diffview history cannot preserve this filename literally. "
        .. "Use repository history (<leader>gH) to select the file explicitly.",
      vim.log.levels.WARN
    )
    return
  end
  local command = { cmd = "DiffviewFileHistory", args = {} }
  if selection then
    local first, last = vim.fn.line("v"), vim.fn.line(".")
    command.range = { math.min(first, last), math.max(first, last) }
    vim.cmd.normal({ "\27", bang = true })
  else
    command.args = pin_local and { "--pin-local", "%" } or { "%" }
  end
  vim.api.nvim_cmd(command, {})
end

-- Gitsigns clears its status and emits GitSignsUpdate on detach. Release
-- only mappings still owned by this attachment, including in hidden buffers.
local attached_maps = {}
local function clear_hunk_maps(buf)
  local maps = attached_maps[buf]
  attached_maps[buf] = nil
  for mode, owned in pairs(maps) do
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(buf, mode)) do
      local rhs = owned[mapping.lhsraw]
      if rhs and rhs == (mapping.callback or mapping.rhs) then
        vim.keymap.del(mode, mapping.lhs, { buf = buf, lhs = true })
      end
    end
  end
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
        local maps = {}
        attached_maps[buffer] = maps
        local function map(mode, lhs, rhs, desc)
          vim.keymap.set(mode, lhs, rhs, { buf = buffer, desc = "Git: " .. desc })
          for _, m in ipairs(type(mode) == "table" and mode or { mode }) do
            maps[m] = maps[m] or {}
            maps[m][vim.keycode(lhs)] = rhs
          end
        end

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
    cmd = {
      "DiffviewOpen",
      "DiffviewToggle",
      "DiffviewClose",
      "DiffviewToggleFiles",
      "DiffviewFocusFiles",
      "DiffviewFileHistory",
      "DiffviewRefresh",
      "DiffviewDiffFiles",
      "DiffviewDiffDirs",
      "DiffviewMergeFiles",
      "DiffviewWorktreeOverview",
      "DiffviewLog",
    },
    keys = {
      -- stylua: ignore start
      { "<leader>gd", "<cmd>DiffviewToggle<cr>",                   desc = "Diffview: toggle" },
      { "<leader>gD", "<cmd>DiffviewClose<cr>",                    desc = "Diffview: close" },
      { "<leader>gh", function() current_file_history(false, false) end, desc = "File history (current file)" },
      { "<leader>gh", function() current_file_history(false, true) end, mode = "x", desc = "File history (selected lines)" },
      { "<leader>gH", "<cmd>DiffviewFileHistory<cr>",              desc = "File history (repo)" },
      { "<leader>gl", function() current_file_history(true, false) end, desc = "File history vs working copy" },
      { "<leader>gw", "<cmd>DiffviewWorktreeOverview<cr>",         desc = "Git worktrees overview" },
      -- stylua: ignore end
    },
    opts = function()
      return {
        keymaps = diffview_help_keys(),
        enhanced_diff_hl = true, -- punchier highlighting for +/- lines
        view = {
          -- Three-pane merge view: OURS and THEIRS above the editable result.
          -- BASE is available to conflict actions without a separate BASE pane.
          merge_tool = {
            layout = "diff3_mixed",
            disable_diagnostics = true, -- LSP errors mid-conflict are noise
          },
        },
        file_panel = {
          listing_style = "tree", -- "list" is flatter; tree is easier to scan
          win_config = { width = 35 },
        },
      }
    end,
  },
}
