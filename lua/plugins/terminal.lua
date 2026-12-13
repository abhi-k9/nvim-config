-- lua/plugins/terminal.lua
--
-- toggleterm — float / horizontal / vertical terminals and named
-- terminals you can summon (e.g. a "lazygit" terminal).

local Settings = require("config.settings")
-- Keep separate handles only when requested. Existing processes are never
-- killed merely because the editor moves to another project.
local lazygit_terms = {}

-- A Git review tab can belong to a linked worktree while the editor's
-- global cwd still names the original project. Resolve this on every use.
local function terminal_project()
  local review = vim.t.git_review
  return review and review.root or Settings.project_root()
end

local function toggle(direction)
  return function()
    -- Resolve the literal active cwd at invocation, including window-local
    -- directories with spaces or a literal "$NAME" component.
    require("toggleterm").toggle(vim.v.count, nil, ".", direction)
  end
end

return {
  -- -------------------------------------------------------------------------
  -- toggleterm
  -- -------------------------------------------------------------------------
  {
    "abhi-k9/toggleterm.nvim",
    init = function(plugin)
      if package.loaded.toggleterm then return end
      -- Lazy's generic stubs parse counts as line ranges. Register only
      -- Toggleterm's standalone command definitions here. They pass the
      -- original arguments through, even for :42TermExec on an empty line.
      local entry = plugin.dir .. "/lua/toggleterm/commands.lua"
      if not vim.uv.fs_stat(entry) then
        vim.notify(
          "Run :Lazy restore toggleterm.nvim and restart to enable terminal commands",
          vim.log.levels.WARN
        )
        return
      end
      dofile(entry).register(function()
        require("lazy").load({ plugins = { plugin.name } })
        return require("toggleterm")
      end)
    end,
    -- <C-\> is mapped in NORMAL mode only. toggleterm's own open_mapping
    -- would also map it in terminal mode, but <C-\> is the prefix of the
    -- built-in <C-\><C-n>; a terminal-mode map would make that escape wait
    -- or break. From inside the terminal: <Esc><Esc> (keymaps.lua), then
    -- <C-\>.
    keys = {
      -- stylua: ignore start
      { "<C-\\>",     toggle("float"),      desc = "Toggle floating terminal" },
      { "<leader>tt", toggle("float"),      desc = "Float terminal" },
      { "<leader>ts", "<cmd>TermSelect<cr>", desc = "Select an existing terminal" },
      { "<leader>tm", "<cmd>TermManage<cr>", desc = "Manage terminals" },
      { "<leader>tp", function()
          require("toggleterm").select({ project = terminal_project() })
        end, desc = "Select a project terminal" },
      { "<leader>th", toggle("horizontal"), desc = "Horizontal terminal" },
      { "<leader>tv", toggle("vertical"),   desc = "Vertical terminal" },
      { "<leader>tg", function()                                  -- lazygit in a float
          local key = Settings.get("terminal.lazygit_per_project", false)
              and terminal_project() or "session"
          local lazygit_term = lazygit_terms[key]
          -- A manual :bwipeout can remove the job before its exit callback.
          -- Recheck ownership so a later mapping cannot revive a stale handle.
          if lazygit_term and lazygit_term.bufnr and not vim.api.nvim_buf_is_valid(lazygit_term.bufnr) then
            lazygit_terms[key], lazygit_term = nil, nil
          end
          if not lazygit_term then
            if vim.fn.executable("lazygit") == 0 then
              vim.notify("lazygit is not on PATH", vim.log.levels.WARN)
              return
            end
            -- Hidden jobs share Toggleterm's numeric registry. Keep them above
            -- the signed integer range used by Normal-mode counts.
            local terminals = require("toggleterm.terminal")
            local id = 2147483648
            while terminals.get(id, true) do id = id + 1 end
            lazygit_term = terminals.Terminal:new({
              id = id,
              cmd = { "lazygit" }, -- direct argv avoids shell-specific quoting
              display_name = "LazyGit",
              dir = ".", -- preserve literal cwd as for the shell mappings
              hidden = true,
              direction = "float",
              float_opts = { border = "rounded" },
              -- Replaces the opts.on_create below: no window-nav keys in
              -- the float, and <Esc> reaches lazygit at once instead of
              -- after the <Esc><Esc> timeout (keymaps.lua).
              on_create = function(term)
                vim.keymap.set("t", "<Esc>", "<Esc>", { buf = term.bufnr, nowait = true, desc = "Pass Escape to Lazygit" })
              end,
              -- Quitting lazygit (q) ends the job; drop the handle so the
              -- next press starts a fresh one rather than toggling a
              -- dead terminal.
              on_exit = function()
                if lazygit_terms[key] == lazygit_term then lazygit_terms[key] = nil end
              end,
            })
          end
          lazygit_term:toggle()
          -- Publish a handle only after a successful launch.
          lazygit_terms[key] = lazygit_term
        end, desc = "Lazygit" },
      -- stylua: ignore end
    },
    opts = {
      size = function(term)
        if term.direction == "horizontal" then
          return 15
        elseif term.direction == "vertical" then
          return math.floor(vim.o.columns * 0.4)
        end
        -- Float and tab layouts do not use the split size.
      end,
      -- We do NOT set `open_mapping` here. The `<C-\>` chord is already
      -- declared in `keys = { ... }` above; setting both made toggleterm
      -- register the mapping twice and made the source of truth ambiguous.
      --
      -- Inherit the configured shell unless explicitly overridden. "legacy"
      -- retains the earlier Windows PowerShell preference for users who want it.
      shell = function()
        local shell = Settings.get("terminal.shell")
        if type(shell) == "function" then shell = shell() end
        if shell == "legacy" then
          shell = vim.fn.has("win32") == 1 and vim.fn.executable("pwsh") == 1 and "pwsh -NoLogo"
            or nil
        end
        assert(
          shell == nil or type(shell) == "string" and shell ~= "",
          "terminal.shell must be a nonempty string"
        )
        return shell or vim.o.shell
      end,
      -- Map only owned shells. Debugger terminals and picker PTYs keep
      -- their native navigation keys, and LazyGit overrides this callback.
      on_create = function(term)
        local function k(lhs, rhs, desc)
          vim.keymap.set("t", lhs, rhs, { buf = term.bufnr, desc = desc })
        end
        k("<C-h>", "<Cmd>wincmd h<CR>", "Go to left window")
        k("<C-j>", "<Cmd>wincmd j<CR>", "Go to lower window")
        k("<C-k>", "<Cmd>wincmd k<CR>", "Go to upper window")
        k("<C-l>", "<Cmd>wincmd l<CR>", "Go to right window")
      end,
      shade_terminals = true,
      shading_factor = 2,
      start_in_insert = true,
      persist_size = true,
      persist_mode = true,
      -- Opening a shell from a new project never sends it a cd command.
      autochdir = false,
      direction = "float",
      close_on_exit = true,
      float_opts = {
        border = "rounded",
        winblend = 0,
      },
    },
  },
}
