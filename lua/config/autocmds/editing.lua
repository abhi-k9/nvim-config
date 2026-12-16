-- Everyday editing events. Read buffer-specific settings inside callbacks
-- so the same editor can work with different filetypes and projects.

local util = require("config.util")
local augroup = util.augroup
local settings = require("config.settings")

-- Let Neovim expand the filename and modified flag, even in inactive splits.
-- A split can inherit this exact format. Clear only ours when the window is
-- reused for a panel, leaving custom winbars, Diffview and DAP controls alone.
local file_bar = "%=%t %m"
-- An unfocused preview of the same buffer only fires WinNew.
vim.api.nvim_create_autocmd({ "BufWinEnter", "WinNew", "WinEnter", "BufFilePost" }, {
  group = augroup("file_winbar"),
  callback = function()
    local window = vim.wo[0][0]
    local current = window.winbar
    if current ~= "" and current ~= file_bar then return end
    local show = vim.go.winbar == ""
      and settings.boolean("ui.winbar", true)
      and util.is_file_buffer(0)
      and vim.api.nvim_win_get_config(0).relative == ""
    local wanted = show and file_bar or ""
    if current ~= wanted then window.winbar = wanted end
  end,
})

-- ---------------------------------------------------------------------------
-- Highlight on yank — quick visual confirmation that the yank happened.
-- ---------------------------------------------------------------------------
vim.api.nvim_create_autocmd("TextYankPost", {
  group = augroup("highlight_yank"),
  callback = function()
    vim.hl.hl_op({ timeout = 150 })
  end,
})

-- ---------------------------------------------------------------------------
-- Restore cursor to its last position when reopening a file.
-- Skips git commit messages (you usually want a fresh cursor there).
-- This BufReadPost handler runs before filetype detection (see
-- autocmds/init.lua), so the filetype is matched here directly.
-- ---------------------------------------------------------------------------
vim.api.nvim_create_autocmd("BufReadPost", {
  group = augroup("last_loc"),
  callback = function(args)
    local buf = args.buf
    local mark = vim.api.nvim_buf_get_mark(buf, '"')
    if mark[1] == 0 or mark[1] > vim.api.nvim_buf_line_count(buf) then return end
    local cursor = vim.api.nvim_win_get_cursor(0)
    if mark[1] == cursor[1] and mark[2] == cursor[2] then return end
    local ft = vim.bo[buf].filetype
    if ft == "" then ft = vim.filetype.match({ buf = buf }) or "" end
    if ft ~= "gitcommit" and ft ~= "gitrebase" then pcall(vim.api.nvim_win_set_cursor, 0, mark) end
  end,
})

-- ---------------------------------------------------------------------------
-- Equalize split sizes when the host terminal resizes (configurable).
-- nvim_win_call instead of `tabdo`: tabdo fires TabEnter/WinEnter/BufEnter
-- in every tab, which scope.nvim reacts to by re-listing buffers.
-- ---------------------------------------------------------------------------
vim.api.nvim_create_autocmd("VimResized", {
  group = augroup("resize_splits"),
  callback = function()
    if not settings.boolean("editing.equalize_windows", true) then return end
    for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
      vim.api.nvim_win_call(vim.api.nvim_tabpage_get_win(tab), function()
        vim.cmd("wincmd =")
      end)
    end
  end,
})

-- ---------------------------------------------------------------------------
-- Trim trailing whitespace only on full writes. EditorConfig takes
-- precedence when the project specifies trim_trailing_whitespace.
-- Markdown uses two trailing spaces for a line break, so the default
-- skip list includes it. Binary files, patches and large files always
-- skip this pass. A diff window still follows the file's own type.
-- ---------------------------------------------------------------------------
vim.api.nvim_create_autocmd("BufWritePre", {
  group = augroup("trim_whitespace"),
  pattern = "*",
  callback = function(args)
    -- :wa can write a background buffer. Check and edit the event buffer.
    local buf = args.buf
    if vim.bo[buf].binary or vim.bo[buf].filetype == "diff" then return end
    if vim.b[buf].big_file then return end
    local policy = settings.get("editing.trim_whitespace", true)
    if type(policy) == "function" then
      -- Only an explicit true authorizes edits. Bad project callbacks
      -- should neither strip whitespace nor prevent the write itself.
      local ok, result = pcall(policy, buf)
      if not ok or type(result) ~= "boolean" then
        local reason = ok and "expected a boolean" or tostring(result)
        vim.notify_once(
          "editing.trim_whitespace: " .. reason .. ". Skipping trim.",
          vim.log.levels.WARN
        )
        return
      end
      if not result then return end
    elseif type(policy) ~= "boolean" then
      vim.notify_once(
        "editing.trim_whitespace must be a boolean or function. Skipping trim.",
        vim.log.levels.WARN
      )
      return
    elseif not policy then
      return
    end
    if
      vim.tbl_contains(
        settings.string_list("editing.trim_skip_filetypes", { "markdown", "diff" }),
        vim.bo[buf].filetype
      )
    then
      return
    end
    local ec = vim.b[buf].editorconfig
    if type(ec) == "table" and ec.trim_trailing_whitespace ~= nil then return end
    -- Writing a panel to a path must never edit the panel itself.
    if not vim.bo[buf].modifiable or vim.bo[buf].readonly or vim.bo[buf].buftype ~= "" then
      return
    end
    vim.api.nvim_buf_call(buf, function()
      local view = vim.fn.winsaveview()
      -- Auto selection can fall back to quadratic backtracking on long
      -- whitespace runs followed by text. Keep this substitution on the NFA.
      vim.cmd([[keeppatterns %s/\%#=2\s\+$//e]])
      vim.fn.winrestview(view)
    end)
  end,
})

-- ---------------------------------------------------------------------------
-- Disable automatic comment continuation on o, O and Enter. Filetype
-- plugins set formatoptions after startup, so apply this on FileType.
-- ---------------------------------------------------------------------------
vim.api.nvim_create_autocmd("FileType", {
  group = augroup("formatoptions"),
  callback = function(args)
    if settings.boolean("editing.continue_comments", false) then return end
    vim.bo[args.buf].formatoptions = vim.bo[args.buf].formatoptions:gsub("[cro]", "")
  end,
})

-- ---------------------------------------------------------------------------
-- Unlist transient windows and let q dismiss them. Leave q available for
-- macro recording in commit and rebase buffers. Use :cq to abort a commit.
-- ---------------------------------------------------------------------------
local function dismiss_transient()
  if vim.bo.modified then
    vim.notify("Buffer has changes. Save them before closing this window.", vim.log.levels.WARN)
    return
  end
  local ok, err = pcall(vim.cmd.close)
  if ok then return end
  -- :only can leave a help page as the last real window. Switch buffers
  -- there without quitting Neovim, deleting the page or opening a file.
  if tostring(err):match("E444:") or tostring(err):match("E5601:") then
    local alt = vim.fn.bufnr("#")
    if
      alt > 0
      and vim.api.nvim_buf_is_loaded(alt)
      and vim.bo[alt].buflisted
      and (
        util.is_file_buffer(alt)
        or (vim.bo[alt].buftype == "" and vim.api.nvim_buf_get_name(alt) == "")
      )
    then
      ok, err = pcall(vim.api.nvim_win_set_buf, 0, alt)
    else
      ok, err = pcall(vim.cmd.enew)
    end
  end
  if not ok then
    vim.notify(
      "Cannot dismiss this window. Try :new or :buffer. " .. tostring(err),
      vim.log.levels.WARN
    )
  end
end

vim.api.nvim_create_autocmd("FileType", {
  group = augroup("close_with_q"),
  pattern = {
    "help",
    "man",
    "qf",
    "checkhealth",
    "PlenaryTestPopup",
  },
  callback = function(event)
    vim.bo[event.buf].buflisted = false
    if event.match == "checkhealth" then
      -- Neovim's q cancels the check and falls back to :bdelete in the
      -- last window. Add a search hint without replacing that callback.
      local quit = vim.fn.maparg("q", "n", false, true)
      if quit.buffer == 1 and quit.callback and not quit.desc then
        quit.desc = "Close health report"
        vim.fn.mapset(quit)
      end
      return
    end
    if vim.fn.maparg("q", "n", false, true).buffer == 1 then return end
    vim.keymap.set(
      "n",
      "q",
      dismiss_transient,
      { buf = event.buf, silent = true, desc = "Close window" }
    )
  end,
})

vim.api.nvim_create_autocmd("FileType", {
  group = augroup("unlist_transient"),
  pattern = { "gitcommit", "gitrebase" },
  callback = function(event)
    vim.bo[event.buf].buflisted = false
  end,
})

-- ---------------------------------------------------------------------------
-- Auto-create parent directories when saving to a new path
-- (e.g. `:w lua/new/dir/file.lua` works without mkdir).
-- ---------------------------------------------------------------------------
-- Range writes and appends have separate events. They need a directory
-- too, but must never trigger the whole-buffer trim above.
vim.api.nvim_create_autocmd({ "BufWritePre", "FileWritePre", "FileAppendPre" }, {
  group = augroup("auto_mkdir"),
  callback = function(event)
    -- Include legal scheme punctuation, as in git+ssh:// or provider-name://.
    -- Require two characters so Windows drive paths remain filesystem writes.
    if event.match:match("^%a[%w+.-]+:[\\/][\\/]") then return end
    local file = vim.uv.fs_realpath(event.match) or event.match
    vim.fn.mkdir(vim.fn.fnamemodify(file, ":p:h"), "p")
  end,
})

-- ---------------------------------------------------------------------------
-- Check for external file changes on focus gain and terminal events
-- (relies on 'autoread', which is on by default).
-- ---------------------------------------------------------------------------
vim.api.nvim_create_autocmd({ "FocusGained", "TermClose", "TermLeave" }, {
  group = augroup("checktime"),
  callback = function()
    if vim.o.buftype ~= "nofile" then vim.cmd("checktime") end
  end,
})
