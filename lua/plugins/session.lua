-- lua/plugins/session.lua
--
-- auto-session — saves/restores your buffer list, window layout, and cwd
-- per global working directory. Unsaved contents and running jobs are not
-- session backups. Pairs with bufferline + telescope buffers.
--
-- Keymaps live under <leader>w (window+session). Save-session uses the
-- uppercase form (<leader>wS) so the lowercase <leader>ws can keep its
-- "horizontal split" meaning from keymaps.lua.
--
-- Load order: scope.nvim (unless global buffers are selected) and bufferline load at
-- startup because this plugin restores the session in VimEnter and both
-- hook SessionLoadPost; the session picker loads telescope on demand.

-- Directories where auto-restoring a session on a bare `nvim` is more
-- annoying than helpful: home, Downloads, temp dirs and the filesystem
-- root.
--
-- auto-session compares these against getcwd() as plain strings (after
-- stripping trailing "/"), and getcwd() uses the platform's NATIVE
-- separator. So on Windows the entries need backslashes: forward-slash
-- entries such as "C:/Users/me/Downloads" never matched the cwd
-- "C:\Users\me\Downloads", and "/" can't match "C:\". Entries are expanded
-- and realpath-resolved up front: %TEMP% is often an 8.3 short name
-- (C:\Users\JOHNDO~1\...) and macOS $TMPDIR sits behind the /var ->
-- /private/var symlink, while getcwd() reports the long / resolved path.
local settings = require("config.settings")
local suppressed_dirs = {}
do
  local configured = settings.string_list("sessions.suppressed_dirs", nil, true)
  local is_win = vim.fn.has("win32") == 1
  local function add(p)
    if not p or p == "" then return end
    -- Shipped defaults accept conventional home/env paths. Our preprocessing
    -- leaves configured $NAME/globs literal; auto-session's matching layer
    -- later expands them. Use sessions.suppress for exact path comparisons.
    if configured == nil then
      p = vim.fn.expand(p)
    else
      p = settings.resolve(function()
        return p
      end)
    end
    p = vim.uv.fs_realpath(p) or p
    local variants = { p }
    -- Both separator styles on Windows: getcwd() is backslashed normally
    -- but forward-slashed when 'shellslash' is set.
    if is_win then variants = { (p:gsub("/", "\\")), (p:gsub("\\", "/")) } end
    for _, v in ipairs(variants) do
      if not vim.tbl_contains(suppressed_dirs, v) then table.insert(suppressed_dirs, v) end
    end
  end
  if configured ~= nil then
    for _, path in ipairs(configured) do
      add(path)
    end
  else
    add("~")
    add("~/Downloads")
    add(vim.env.TEMP)
    add(vim.env.TMP)
    add(vim.env.TMPDIR)
    if is_win then
      add((vim.env.SystemDrive or "C:") .. "\\")
    else
      add("/tmp")
      table.insert(suppressed_dirs, "/")
    end
  end
end

local session_policy = require("config.session")
local panels = require("config.session_panels")()
local scope_restore_failed = false

-- auto-session 02a5588 drops the delete result. Telescope interprets nil
-- as success. Use its action API only for the lifetime of this picker.
local function install_delete_action(picker)
  picker.session_delete_retry = true
  require("auto-session.pickers.telescope_actions").delete_session:replace(function(prompt)
    local current = require("telescope.actions.state").get_current_picker(prompt)
    current:delete_selection(function(entry)
      return require("auto-session").delete_session_file(entry.path, entry.display())
    end)
  end)
end

local function enable_delete_retry(picker)
  if picker.session_delete_retry then return end
  install_delete_action(picker)
  -- Resume clears action replacements and reuses attach_mappings without
  -- running on_complete for the cached results. Keep the backend's bindings.
  local attach = picker.attach_mappings
  picker.attach_mappings = function(prompt, map)
    install_delete_action(require("telescope.actions.state").get_current_picker(prompt))
    return attach(prompt, map)
  end
end

return {
  "abhi-k9/auto-session",
  branch = "main",
  commit = "f7bb6a3ee0cb808788aeb4e9475d5e7d9d68f3eb",
  lazy = false, -- must hook into VimEnter early
  config = function(_, opts)
    local session = require("auto-session")
    -- Setup captures save_session for :AutoSession save and <leader>wS.
    -- Install the same atomic writer used by autosave before registration.
    session_policy.attach(
      session,
      require("config.session_store"),
      panels.recover,
      panels.prepare_autosave
    )
    session.setup(opts)
  end,
  keys = {
    -- stylua: ignore start
    { "<leader>wf", "<cmd>AutoSession search<cr>",  desc = "Find session" },
    { "<leader>wS", "<cmd>AutoSession save<cr>",    desc = "Save session" },
    { "<leader>wr", "<cmd>AutoSession restore<cr>", desc = "Restore session" },
    { "<leader>wD", "<cmd>AutoSession delete<cr>",  desc = "Delete saved session" },
    -- stylua: ignore end
    -- Neovim's ZR (:restart) saves and restores its own session, written
    -- before pre_save_cmds run (so with neo-tree and DAP windows), and
    -- auto-session restores on top of it. :restart! skips Neovim's
    -- session; the old instance auto-saves and the new one auto-restores.
    -- 9ZR keeps its meaning: don't check for changes.
    {
      "ZR",
      function()
        vim.cmd(vim.v.count == 9 and "restart! +qall!" or "restart!")
      end,
      desc = "Restart Neovim (auto-session restores)",
    },
  },
  opts = {
    -- Only the :AutoSession command; the Session* aliases print a
    -- deprecation notice on every use.
    legacy_cmds = false,
    -- Restoring another project wipes existing buffers, including hidden edits.
    preserve_buffer_on_restore = function(buf)
      return vim.bo[buf].modified
    end,
    auto_save = settings.boolean("sessions.auto_save", true, false),
    auto_restore = settings.boolean("sessions.auto_restore", true, false),
    args_allow_files_auto_save = session_policy.has_work_to_save,
    -- Don't auto-restore in the home directory or a temp dir; restoring a
    -- random session because you ran `nvim` with no args is annoying. The
    -- list (including the platform temp dir) is built above.
    suppressed_dirs = suppressed_dirs,
    pre_restore_cmds = {
      function(session_name)
        -- A session without scope metadata must not inherit the previous map.
        vim.g.ScopeState = nil
        return not session_policy.suppressed(session_name)
      end,
    },

    -- Session picker (:AutoSession search / <leader>wf). load_on_setup
    -- would require telescope at startup just to register
    -- :Telescope session-lens.
    session_lens = {
      load_on_setup = false,
      picker_opts = {
        previewer = true,
        -- auto-session lists review metadata and in-flight writes as layouts.
        -- Ignore both the fixed .tmp name and private mkstemp suffixes.
        file_ignore_patterns = {
          "%.vim%.diffview%.json$",
          "%.vim%.diffview%.json%.tmp$",
          "%.vim%.diffview%.json%." .. string.rep("%w", 6) .. "$",
        },
        on_complete = { enable_delete_retry },
      },
    },

    -- pre_save_cmds runs right before auto-session writes the session
    -- file. We use it to close anything that can't survive a round-trip:
    --
    --   * Neo-tree   – its internal buffer collides with a fresh one on
    --                  restore (E95).
    --   * DAP UI panels and the [dap-terminal]/[dap-repl] buffers — these
    --                  are stateful runtime-only buffers, and `mksession`
    --                  encodes them by name, so restore fails with E94
    --                  ("No matching buffer for [dap-terminal] Debug…")
    --                  when the original child process is long gone.
    pre_save_cmds = {
      panels.close_explorers,
      panels.close,
      -- Serialize scope.nvim's per-tab buffer map into a global so it lands
      -- in the session file (sessionoptions includes "globals"). Runs LAST,
      -- after the dap-buffer wipe above, so the saved map can't reference
      -- buffers we're about to delete.
      session_policy.save_scopes,
    },
    post_save_cmds = { panels.reopen },
    -- Restore saved groups first, then let Scope repair missing owners
    -- from the layout using our file and draft policy. A failed or superseded
    -- restore must not apply stale pins or positions over the newer session.
    post_restore_cmds = {
      function()
        scope_restore_failed = session_policy.restore_scopes() == false
      end,
      function()
        if not scope_restore_failed then
          scope_restore_failed = session_policy.reconcile_scopes() == false
        end
      end,
      -- Scope can recreate hidden buffers after SessionLoadPost. Resolve their
      -- saved pins and positions after restoring visibility.
      function()
        if scope_restore_failed then return end
        local line = package.loaded.bufferline
        if type(line) == "table" then
          if type(line.restore_pins) == "function" then line.restore_pins() end
          if type(line.restore_order) == "function" then line.restore_order() end
        end
      end,
      function()
        -- Reconcile files scope restored after SessionLoadPost without loading DAP.
        local persistence = package.loaded["persistent-breakpoints.api"]
        if persistence then persistence.load_breakpoints() end
      end,
    },

    -- The adapter handles this after checking suppression and ownership.
    -- The backend's type filters cannot distinguish individual review panes.
    close_unsupported_windows = false,
    close_filetypes_on_save = { "checkhealth" },
  },
}
