-- AutoSession restores a window layout and file list per global working
-- directory. Save edits separately. A session cannot resume running jobs.
-- Bufferline registers its SessionLoadPost hooks before startup restore.
-- AutoSession's post_restore_cmds then restore Scope membership when enabled.
--
-- config.session decides what to save and how to restore tab membership.
-- config.session_panels handles panels that only exist while Neovim runs.
local settings = require("config.settings")
local suppressed_dirs = {}
do
  local configured = settings.string_list("sessions.suppressed_dirs", nil, true)
  local is_win = vim.fn.has("win32") == 1
  local util = require("config.util")
  local function add(p)
    if not p or p == "" then return end
    -- Resolve a leading environment variable before anchoring relative
    -- patterns. Otherwise an absolute $ROOT/** ends up below the cwd.
    if p:sub(1, 1) == "$" then p = p:gsub("%$([%w_]+)", vim.uv.os_getenv) end
    p = util.anchor_path(p, vim.fn.getcwd(-1, -1))
    -- Resolve before lexical normalization: alias/.. can be the parent of
    -- the link target. A literal directory may itself contain brackets.
    local real = vim.uv.fs_realpath(p)
    if not real and not is_win then
      -- Preserve the pattern, resolving only its existing directory prefix.
      local prefix, suffix = p:match("^(.*/%.%./)(.*)$")
      local parent = prefix and vim.uv.fs_realpath(prefix)
      if parent then p = util.join_relative(parent, suffix) end
    end
    p = vim.fs.normalize(real or p, { plain = true })
    if not vim.tbl_contains(suppressed_dirs, p) then table.insert(suppressed_dirs, p) end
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
      add("/")
    end
  end
end

local session_policy = require("config.session")
local panels = require("config.session_panels")()

return {
  "abhi-k9/auto-session",
  branch = "main",
  commit = "fab45b5866ec97ff5f72b6db731e61c76c762a17",
  lazy = false, -- must hook into VimEnter early
  keys = {
    -- stylua: ignore start
    { "<leader>wf", "<cmd>AutoSession search<cr>",  desc = "Find session" },
    { "<leader>wS", "<cmd>AutoSession save<cr>",    desc = "Save named or directory layout" },
    { "<leader>wr", "<cmd>AutoSession restore<cr>", desc = "Restore directory session" },
    { "<leader>wD", "<cmd>AutoSession delete<cr>",  desc = "Delete directory session" },
    -- stylua: ignore end
    -- Use :restart! so only AutoSession writes the layout. Plain :restart
    -- would save a second layout before the panel cleanup hooks run.
    -- Keep the special 9ZR behavior that skips the check for unsaved changes.
    {
      "ZR",
      function()
        vim.cmd(vim.v.count == 9 and "restart! +qall!" or "restart!")
      end,
      desc = "Restart Neovim (auto-session restores)",
    },
  },
  opts = {
    -- Use :AutoSession subcommands. The Session* aliases are deprecated.
    legacy_cmds = false,
    -- Nested SessionWritePost lets Diffview save its review even on exit.
    atomic_save = { nested_events = true, follow_symlinks = false },
    restart_wait_ms = 5000,
    companion_files = {
      {
        suffix = ".diffview.json",
        -- Clear stale review data when Diffview has no active listener.
        clear_on_save = function()
          return not package.loaded["diffview.session"]
        end,
      },
    },
    -- Preserve unsaved edits, including those in hidden buffers, when
    -- AutoSession clears the old project's buffers.
    preserve_buffer_on_restore = function(buf)
      return vim.bo[buf].modified
    end,
    auto_save = settings.boolean("sessions.auto_save", true, false),
    auto_restore = settings.boolean("sessions.auto_restore", true, false),
    args_allow_files_auto_save = session_policy.has_work_to_save,
    -- Avoid restoring an unrelated project when starting in a common
    -- directory such as home or /tmp. AutoSession matches these globs
    -- against the global working directory.
    suppressed_dirs = suppressed_dirs,
    pre_restore_cmds = {
      function(session_name)
        -- A session without scope metadata must not inherit the previous map.
        vim.g.ScopeState = nil
        return not session_policy.suppressed(session_name)
      end,
    },

    -- Load Telescope only when the user opens the session picker.
    session_lens = {
      load_on_setup = false,
      -- The fork filters metadata and staged files before creating picker rows.
      picker_opts = { previewer = true },
    },

    -- Apply the user's suppression rule before either writing a session
    -- or deleting one that has become empty.
    should_autosave = function(name, _empty)
      return not session_policy.suppressed(name)
    end,
    close_unsupported_windows = {
      preserve_buftypes = { "" },
      preserve_window = panels.preserve_window,
    },
    -- Close temporary panels before :mksession records their names.
    -- Otherwise a new Neo-tree buffer can collide with the saved one (E95)
    -- or a debugger terminal can be missing when the layout loads (E94).
    pre_save_cmds = {
      panels.close_explorers,
      panels.close,
      -- Capture tab membership last, after removing temporary buffers.
      session_policy.save_scopes,
    },
    save_complete_cmds = { panels.complete },
    post_restore_cmds = {
      session_policy.restore_buffers,
      -- A separate hook lets breakpoints load even if tab grouping fails.
      function()
        -- Include files Scope restored after SessionLoadPost. Keep DAP lazy.
        local persistence = package.loaded["persistent-breakpoints.api"]
        if persistence then persistence.load_breakpoints() end
      end,
    },
  },
}
