-- Toggleterm manages numbered shells and a separate hidden LazyGit job.
-- A new process starts in the active directory. Toggling a running process
-- leaves its working directory alone.

local Settings = require("config.settings")
-- Reuse one LazyGit job unless terminal.lazygit_per_project is enabled.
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
    -- Map Ctrl-\ only in Normal mode. Toggleterm's open_mapping would also
    -- bind it in Terminal mode, delaying the built-in Ctrl-\ Ctrl-n escape.
    -- Press Esc twice to leave Terminal mode, then Ctrl-\ to hide the float.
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
              -- LazyGit handles its own navigation and needs Escape immediately.
              -- Override the shell keymaps and the global double-Escape timeout.
              on_create = function(term)
                vim.keymap.set("t", "<Esc>", "<Esc>", { buf = term.bufnr, nowait = true, desc = "Pass Escape to Lazygit" })
              end,
              -- Only release this job's handle. A replacement can start
              -- before the previous job's exit callback runs.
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
      -- Default to Neovim's shell. The "legacy" setting prefers pwsh on
      -- Windows when it is available.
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
