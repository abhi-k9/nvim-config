-- Global mappings are registered before plugins load. For a shortcut tied
-- to a plugin, start with its spec in lua/plugins/. Prefix labels live in
-- plugins/which-key.lua. The searchable list combines live mappings with
-- the index generated from docs/cheatsheets/keymaps.html.

local map = vim.keymap.set
map("n", "<leader>h", "<cmd>ConfigHelp<cr>", { desc = "Workflow guides" })
map("n", "<leader>ci", "<cmd>ClangCompileInfo<cr>", { desc = "Inspect compile commands" })
-- Leave the command line open for Scoper's project-relative path completion.
map("n", "<leader>cI", ":<C-u>ScoperCompileInfo ", { desc = "Inspect another source file" })
map("n", "<leader>wp", "<cmd>ScoperShow<cr>", { desc = "Scoper panel" })
map("n", "<leader>wi", "<cmd>WorkspaceInfo<cr>", { desc = "Workspace summary" })
local settings = require("config.settings")
local navigation = settings.boolean("mappings.navigation", true)

-- ---------------------------------------------------------------------------
-- Navigation and popup dismissal
-- ---------------------------------------------------------------------------
-- Esc dismisses only floats tagged by LSP, diagnostics or Gitsigns.
-- Closing every float would also remove persistent UI such as syntax context.
local ESC_CLOSE_WIN_VARS = { "lsp_floating_bufnr", "gitsigns_preview" }
map("n", "<Esc>", function()
  vim.cmd("nohlsearch")
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    -- Closing a popup can fire WinClosed hooks that close its companions,
    -- invalidating later entries in this snapshot.
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_config(win).relative ~= "" then
      for _, var in ipairs(ESC_CLOSE_WIN_VARS) do
        if vim.w[win][var] ~= nil then
          pcall(vim.api.nvim_win_close, win, false)
          break
        end
      end
    end
  end
end, { desc = "Clear hlsearch & dismiss floats" })

-- Move by displayed lines when text wraps. A count such as 5j still
-- counts real lines, so relative line numbers remain useful.
-- stylua: ignore start
if navigation then
  map({ "n", "x" }, "j", "v:count == 0 ? 'gj' : 'j'", { expr = true, silent = true, desc = "Down (display line)" })
  map({ "n", "x" }, "k", "v:count == 0 ? 'gk' : 'k'", { expr = true, silent = true, desc = "Up (display line)" })
end
-- stylua: ignore end

-- Center the destination and reveal search matches inside closed folds.
if navigation then
  map("n", "n", "nzzzv", { desc = "Next search match (centered)" })
  map("n", "N", "Nzzzv", { desc = "Previous search match (centered)" })
  -- Neoscroll replaces these at VeryLazy. Keep centering without plugins
  -- and when reduced motion skips the animation provider.
  map({ "n", "x" }, "<C-d>", "<C-d>zz", { desc = "Half page down (centered)" })
  map({ "n", "x" }, "<C-u>", "<C-u>zz", { desc = "Half page up (centered)" })
end

-- Hold Alt-h or Alt-l to scroll long lines in a window with wrap off.
local HSCROLL_STEP = 16
if navigation then
  map("n", "<A-l>", HSCROLL_STEP .. "zl", { desc = "Scroll right" })
  map("n", "<A-h>", HSCROLL_STEP .. "zh", { desc = "Scroll left" })
  -- Same in visual mode so you can scroll while keeping a selection.
  map("x", "<A-l>", HSCROLL_STEP .. "zl", { desc = "Scroll right" })
  map("x", "<A-h>", HSCROLL_STEP .. "zh", { desc = "Scroll left" })
end

-- Use mode "x" for Visual mappings throughout this file. Mode "v" also
-- covers Select mode, where typing should replace a snippet placeholder.
-- Reselect the text after each indent so another > or < works immediately.
map("x", "<", "<gv", { desc = "Indent left (keep selection)" })
map("x", ">", ">gv", { desc = "Indent right (keep selection)" })

-- Alt-j/k moves and reindents a selection. While Visual mode is active,
-- the marks '< and '> still refer to the previous selection. Read the
-- live endpoints first and clamp the count before leaving Visual mode.
-- A move past the file edge then leaves the selection intact.
local function move_selection(down)
  local n = vim.v.count1
  local s, e = vim.fn.line("v"), vim.fn.line(".")
  if s > e then
    s, e = e, s
  end
  n = down and math.min(n, vim.fn.line("$") - e) or math.min(n, s - 1)
  if n <= 0 then return end
  vim.cmd("normal! \27") -- leave visual so '< / '> are written
  vim.cmd(down and ("'<,'>move '>+" .. n) or ("'<,'>move '<-" .. (n + 1)))
  vim.cmd("normal! gv=gv")
end
-- stylua: ignore start
map("x", "<A-j>", function() move_selection(true) end,  { desc = "Move selection down" })
map("x", "<A-k>", function() move_selection(false) end, { desc = "Move selection up" })
-- stylua: ignore end

-- :move inserts after its destination, so moving up needs one extra
-- line of offset. Skip a zero-distance move to avoid an invalid range.
map("n", "<A-j>", function()
  local n = math.min(vim.v.count1, vim.fn.line("$") - vim.fn.line("."))
  if n > 0 then
    vim.cmd("m .+" .. n)
    vim.cmd("normal! ==")
  end
end, { desc = "Move line down (count ok)" })
map("n", "<A-k>", function()
  local n = math.min(vim.v.count1, vim.fn.line(".") - 1)
  if n > 0 then
    vim.cmd("m .-" .. (n + 1))
    vim.cmd("normal! ==")
  end
end, { desc = "Move line up (count ok)" })

-- Visual P preserves the register. Repeated pastes reuse the original text.
map("x", "p", "P", { desc = "Paste without yanking replaced" })

-- ---------------------------------------------------------------------------
-- Closing buffers
-- ---------------------------------------------------------------------------
-- A raw deletion can close every split displaying the buffer. The shared
-- helper finds replacements first, including for Bufferline and the pickers.
local util = require("config.util")

local function smart_bdelete(force)
  local cur = vim.api.nvim_get_current_buf()
  -- Only the explicit discard mapping may throw away unsaved file edits.
  local status = util.delete_buffer_keep_windows(cur, force)
  if status == "skipped" then
    vim.notify(
      "Buffer kept open: unsaved changes. Save with :write, or <leader>bD to discard changes.",
      vim.log.levels.WARN
    )
  elseif status == "failed" then
    vim.notify("Buffer could not be closed. Inspect :messages for the error.", vim.log.levels.WARN)
  end
end

map("n", "<leader>bd", function()
  smart_bdelete(false)
end, { desc = "Close buffer (keep window)" })
map("n", "<leader>bD", function()
  smart_bdelete(true)
end, { desc = "Close buffer and discard changes" })

-- ---------------------------------------------------------------------------
-- Windows
-- ---------------------------------------------------------------------------
-- Ctrl-h/j/k/l moves between splits in the same directions as the cursor.
map("n", "<C-h>", "<C-w>h", { desc = "Window: left" })
map("n", "<C-j>", "<C-w>j", { desc = "Window: down" })
map("n", "<C-k>", "<C-w>k", { desc = "Window: up" })
map("n", "<C-l>", "<C-w>l", { desc = "Window: right" })

-- Resize splits with Ctrl-arrows.
-- stylua: ignore start
map("n", "<C-Up>",    "<cmd>resize +2<cr>",         { desc = "Resize ↑" })
map("n", "<C-Down>",  "<cmd>resize -2<cr>",         { desc = "Resize ↓" })
map("n", "<C-Left>",  "<cmd>vertical resize -2<cr>",{ desc = "Resize ←" })
map("n", "<C-Right>", "<cmd>vertical resize +2<cr>",{ desc = "Resize →" })
-- stylua: ignore end

-- stylua: ignore start
map("n", "<leader>ws", "<cmd>split<cr>",  { desc = "Split horizontally" })
map("n", "<leader>wv", "<cmd>vsplit<cr>", { desc = "Split vertically" })
map("n", "<leader>wc", function()
  -- Floating windows do not count when deciding whether :close can work.
  local normal = vim.tbl_filter(function(w)
    return vim.api.nvim_win_get_config(w).relative == ""
  end, vim.api.nvim_tabpage_list_wins(0))
  if vim.api.nvim_win_get_config(0).relative == "" and #normal <= 1 and #vim.api.nvim_list_tabpages() == 1 then
    vim.notify("Last window — <leader>bd closes the buffer, :q quits", vim.log.levels.INFO)
    return
  end
  vim.cmd("close")
end, { desc = "Close window" })
map("n", "<leader>wo", "<cmd>only<cr>",   { desc = "Close other windows" })
-- stylua: ignore end

-- ---------------------------------------------------------------------------
-- Window zoom toggle (<leader>wm — "maximize")
-- ---------------------------------------------------------------------------
-- Resize in place so fixed-width panels such as Neo-tree can be zoomed.
-- Each tab keeps its own split sizes until the next toggle.
local function zoom_layout_key()
  -- winrestcmd addresses window numbers, so order and split orientation
  -- matter even when the set of window IDs has not changed. winlayout()
  -- includes both while excluding floating windows and transient sizes.
  return vim.json.encode(vim.fn.winlayout())
end

local function toggle_window_zoom()
  if vim.t.zoom_state then
    local state = vim.t.zoom_state
    vim.t.zoom_state = nil
    if state.layout == zoom_layout_key() then
      pcall(vim.cmd, state.restore_cmd)
    else
      vim.cmd("wincmd =")
    end
    -- Only put back flags this toggle cleared on the original split/buffer.
    -- A panel or user may have established a new sizing policy meanwhile.
    if
      vim.api.nvim_win_is_valid(state.win)
      and vim.api.nvim_win_get_tabpage(state.win) == vim.api.nvim_get_current_tabpage()
      and vim.api.nvim_win_get_buf(state.win) == state.buf
    then
      if state.fixwidth then vim.wo[state.win].winfixwidth = true end
      if state.fixheight then vim.wo[state.win].winfixheight = true end
    end
    return
  end
  if vim.fn.winnr("$") == 1 then
    vim.notify("Only one window — nothing to zoom", vim.log.levels.INFO)
    return
  end
  local win = vim.api.nvim_get_current_win()
  vim.t.zoom_state = {
    restore_cmd = vim.fn.winrestcmd(),
    layout = zoom_layout_key(),
    buf = vim.api.nvim_win_get_buf(win),
    win = win,
    fixwidth = vim.wo[win].winfixwidth,
    fixheight = vim.wo[win].winfixheight,
  }
  -- Clear winfix settings so neo-tree (or any other fixed-size window)
  -- can actually grow. Restored on un-zoom.
  vim.wo[win].winfixwidth = false
  vim.wo[win].winfixheight = false
  -- stylua: ignore start
  vim.cmd("wincmd _")  -- max height
  vim.cmd("wincmd |")  -- max width
  -- stylua: ignore end
end

map("n", "<leader>wm", toggle_window_zoom, { desc = "Zoom window (toggle)" })

-- ---------------------------------------------------------------------------
-- File / quit
-- ---------------------------------------------------------------------------
-- Ctrl-s writes the whole file in Normal, Insert and Visual mode.
-- Leave Visual mode first so :write cannot use a selection as its range.
-- Insert-mode Ctrl-s replaces signature help, available via <leader>lk.
local function guarded_write()
  if vim.bo.buftype ~= "" then return end -- UI/special buffer → nothing to write
  vim.cmd("write")
end
map("n", "<C-s>", guarded_write, { desc = "Save" })
map("i", "<C-s>", function()
  guarded_write()
  vim.cmd("stopinsert")
end, { desc = "Save (leaves insert)" })
map("x", "<C-s>", function()
  vim.cmd("normal! \27")
  guarded_write()
end, { desc = "Save" })

-- stylua: ignore start
map("n", "<leader>W", "<cmd>wa<cr>",        { desc = "Save all" })
map("n", "<leader>q", "<cmd>confirm q<cr>", { desc = "Quit" })
map("n", "<leader>Q", "<cmd>qa!<cr>",       { desc = "Quit all and discard changes" })
-- stylua: ignore end

-- ---------------------------------------------------------------------------
-- Insert mode — undo granularity (prose buffers only)
-- ---------------------------------------------------------------------------
-- In prose, let u undo the last phrase instead of a whole paragraph.
-- Restrict this to selected filetypes because <C-g>u also limits what
-- dot repeats, and mapped punctuation can prevent abbreviation expansion.
local UNDO_BREAK_CHARS = { ",", ".", "!", "?", ";", ":" }
local undo_group = vim.api.nvim_create_augroup("user_undo_break", { clear = true })
local prose_maps = {}
vim.api.nvim_create_autocmd("BufWipeout", {
  group = undo_group,
  callback = function(ev)
    prose_maps[ev.buf] = nil
  end,
})
vim.api.nvim_create_autocmd("FileType", {
  group = undo_group,
  desc = "Undo break after punctuation in prose buffers",
  callback = function(ev)
    -- Policy can change while the same buffer stays open. Remove only owned
    -- mappings, even when its old punctuation is absent from the new policy.
    if prose_maps[ev.buf] then
      prose_maps[ev.buf].release()
      prose_maps[ev.buf] = nil
    end
    if
      settings.get("editing.prose_undo", true) == false
      or not settings.boolean("editing.prose_undo.enabled", true)
    then
      return
    end
    local filetypes =
      settings.string_list("editing.prose_undo.filetypes", { "markdown", "text", "gitcommit" })
    if not vim.tbl_contains(filetypes, vim.bo[ev.buf].filetype) then return end
    local owner = require("config.mapping_owner").new(ev.buf, { only_free = true })
    prose_maps[ev.buf] = owner
    for _, ch in ipairs(settings.string_list("editing.prose_undo.chars", UNDO_BREAK_CHARS)) do
      -- Do not replace an independent buffer-local mapping. FileType hooks
      -- and user remaps may already own this character.
      if type(ch) == "string" and vim.fn.strchars(ch) == 1 then
        owner.set("i", ch, ch .. "<C-g>u", "Undo break after " .. ch)
      end
    end
  end,
})

-- ---------------------------------------------------------------------------
-- Diagnostics (works without LSP too, e.g. for lint plugins)
-- ---------------------------------------------------------------------------
-- Keep Neovim's diagnostic jumps. Show the destination message without
-- moving focus, and add ]e and [e for errors only.
vim.diagnostic.config({
  jump = {
    on_jump = function(diagnostic, bufnr)
      -- Neovim schedules this callback and reads the jump window's buffer
      -- later. A cursor float uses the focused window's current position.
      if bufnr ~= vim.api.nvim_get_current_buf() then return end
      if diagnostic.bufnr and diagnostic.bufnr ~= bufnr then return end
      vim.diagnostic.open_float({ bufnr = bufnr, scope = "cursor", focus = false })
    end,
  },
})
local function jump_error(direction)
  vim.diagnostic.jump({ count = direction * vim.v.count1, severity = vim.diagnostic.severity.ERROR })
end
map("n", "]e", function()
  jump_error(1)
end, { desc = "Next diagnostic error" })
map("n", "[e", function()
  jump_error(-1)
end, { desc = "Previous diagnostic error" })
map("n", "<leader>ld", vim.diagnostic.open_float, { desc = "Line diagnostics" })

-- Long messages can run off the right edge. Virtual lines wrap below
-- the code. Use <leader>ld to inspect a message without changing the display.
map("n", "<leader>lv", function()
  require("config.diagnostics").toggle_virtual_lines()
end, { desc = "Toggle diagnostic virtual text / lines" })

-- ---------------------------------------------------------------------------
-- Terminal-mode escape
-- ---------------------------------------------------------------------------
-- A single Esc reaches the terminal program after timeoutlen. A terminal
-- that needs it immediately can set a local nowait mapping (see LazyGit).
map("t", "<Esc><Esc>", [[<C-\><C-n>]], { desc = "Exit terminal mode" })
