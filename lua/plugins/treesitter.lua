-- lua/plugins/treesitter.lua
--
-- Treesitter, on the new `main` branch of both nvim-treesitter and
-- nvim-treesitter-textobjects.
--
-- Why `main`: `master` is frozen and calls helpers Neovim removed
-- (textobjects/move errors like "tsrange.lua:27: attempt to call method
-- 'start'" on 0.12). The two plugins' `main` branches must be used
-- together, so both specs select main; lazy-lock.json records their commits.
--
-- `main` specifics:
--   * lazy = false is required (the plugin doesn't support lazy-loading).
--   * setup() before install(); install() returns an async task — not
--     waited on, so parsers build in the background.
--   * highlighting/indent aren't automatic: the FileType autocmd below
--     enables them, and installs a missing parser on first use.
--   * parsers are compiled locally, so the `tree-sitter` CLI (0.26.1+) and
--     a C compiler are required.
--   * incremental selection comes from Neovim 0.12 itself: in visual mode
--     `an` / `in` grow / shrink the selection by node, `]n` / `[n` move it.

-- The `doxygen` parser doesn't run on its own files — it's *injected*
-- into C/C++ comment nodes by the c/cpp queries that ship with
-- nvim-treesitter. Once present, `@param`, `@brief`, `[in,out]`,
-- `\code`/`\endcode`, etc. inside `///` and `/** ... */` comments get
-- their own highlight groups and become navigable nodes. Without it,
-- the doxygen tags are just plain-comment colored text.
local PARSERS = {
  "bash",
  "c",
  "cpp",
  "css",
  "diff",
  "dockerfile",
  "doxygen",
  -- Installed up front: nvim often runs as $GIT_EDITOR for a few seconds,
  -- and quitting kills an on-demand parser build mid-way.
  "git_rebase",
  "gitcommit",
  "go",
  "html",
  "javascript",
  "json",
  "lua",
  "luadoc",
  "luap",
  "markdown",
  "markdown_inline",
  "python",
  "query",
  "regex",
  "rust",
  "scheme",
  "toml",
  "tsx",
  "typescript",
  "vim",
  "vimdoc",
  "yaml",
}

-- NOTE: scheme has a treesitter parser (highlighting) but this config selects
-- no Scheme LSP or external formatter. The FileType autocmd below starts
-- it like any other parser once `:TSUpdate` compiles it. For structural
-- editing (paredit/parinfer-style), add a dedicated plugin; none is
-- bundled.

-- NOTE: there is intentionally NO "jsonc" here. It was a parser on the old
-- `master` branch but does not exist on `main` (which has json / json5 /
-- jsonnet only), so listing it made install() emit
-- "skipping unsupported language: jsonc". Nothing maps jsonc -> json
-- automatically (core's ft_to_lang only covers help/checkhealth), so
-- jsonc-filetype files (.jsonc, tsconfig.json, VS Code settings.json,
-- .eslintrc, …) fall back to Vim's built-in syntax — which is fine and
-- comment-aware. To get treesitter highlighting on them instead, add
-- "json5" above and `vim.treesitter.language.register("json5", "jsonc")`
-- (json5 tolerates comments + trailing commas; plain json would mark them
-- as errors). Not done by default: json5 is a looser superset and ships
-- no folds/indents queries on main.

return {
  -- -------------------------------------------------------------------------
  -- nvim-treesitter — parser manager. On main this is a much smaller
  -- plugin: it installs parsers and exposes an indentexpr helper, and
  -- that's about it. Highlighting comes from Neovim's built-in
  -- vim.treesitter.start(), which we trigger ourselves on FileType.
  -- -------------------------------------------------------------------------
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false, -- REQUIRED — see top-of-file comment.
    build = function(plugin)
      local parsers = plugin and require("lazy.core.plugin").values(plugin, "opts", false).parsers
        or require("config.tool_intent").option("parsers", PARSERS)
      if
        require("config.tool_intent").parser_provisioning(parsers)
        and require("config.tooling").parsers_ready()
      then
        vim.cmd.TSUpdate()
      end
    end,
    -- Not setup() options: config() installs them, and
    -- scripts/offline-seed-check.lua reads them from the resolved spec.
    opts = { parsers = require("config.tool_intent").option("parsers", PARSERS) },
    config = function(_, opts)
      -- setup() MUST be called first; it's what attaches the install
      -- function to the module table. No options needed for our use.
      local ts = require("nvim-treesitter")
      ts.setup()

      -- Enable highlighting (and optional indent) on every FileType.
      -- pcall'd so filetypes without an installed parser don't throw —
      -- common on first launch before install() finishes in the
      -- background, or for filetypes outside PARSERS.
      -- Highlighting + treesitter indent for one buffer.
      --   * big_file buffers (vim.b.big_file, set in autocmds/bigfile.lua on
      --     BufReadPre) are skipped here rather than relying on autocmd
      --     ordering to switch treesitter off again afterwards.
      --   * treesitter indent only when the language ships `indents.scm`;
      --     query.get() is pcall'd because it throws when a query file is
      --     on rtp without its parser.
      local indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
      local function attach(buf)
        if vim.b[buf].big_file then return end
        pcall(vim.treesitter.start, buf)
        local lang = vim.treesitter.language.get_lang(vim.bo[buf].filetype)
        local okq, indents = pcall(vim.treesitter.query.get, lang or "", "indents")
        if lang and okq and indents then vim.bo[buf].indentexpr = indentexpr end
      end

      -- Install a missing parser on first use: opening a filetype that
      -- nvim-treesitter supports but PARSERS doesn't list builds its parser
      -- in the background (needs the tree-sitter CLI), then attaches every
      -- open buffer using that language, including filetype aliases. One
      -- install per language at a time;
      -- without the CLI nothing is recorded, so it starts once the CLI is
      -- on PATH, and a failed install is retried 5 minutes later at the
      -- earliest. Opt out with `vim.g.treesitter_auto_install = false`.
      -- Clearing the FileType group replaces its handler, but scheduled work
      -- from the previous setup can still run after a reload.
      local filetype_handler
      local function current_setup()
        return #vim.api.nvim_get_autocmds({ id = filetype_handler }) > 0
      end
      -- Both the task and its registration can fail before an async callback.
      -- Deliver only the first result, and only to the setup that requested it.
      local function install(languages, done)
        local settled = false
        local function finish(err, success)
          if settled then return end
          settled = true
          vim.schedule(function()
            if current_setup() then done(err, success) end
          end)
        end
        local ok, err = pcall(function()
          ts.install(languages):await(finish)
        end)
        if not ok then finish(err, false) end
      end

      local state = {} -- lang -> { status = "pending" | "failed" | "unavailable", at = os.time() }
      local RETRY_AFTER = 300
      -- The startup batch owns its selected languages until it completes. The
      -- installer reports one result for the batch, so probe each requested
      -- language separately (a different language may have failed).
      local startup, waiting = {}, {}
      if
        require("config.tool_intent").parser_provisioning(opts.parsers)
        and require("config.tooling").parsers_ready()
      then
        for _, lang in ipairs(opts.parsers) do
          startup[lang] = true
        end
        vim.defer_fn(function()
          if not current_setup() then return end
          install(opts.parsers, function(err)
            if err then
              vim.notify(
                "Treesitter: startup parser install failed: " .. tostring(err),
                vim.log.levels.WARN
              )
            end
            startup = {}
            for buf, lang in pairs(waiting) do
              if
                vim.api.nvim_buf_is_loaded(buf)
                and not vim.b[buf].big_file
                and vim.treesitter.language.get_lang(vim.bo[buf].filetype) == lang
              then
                if vim.treesitter.language.add(lang) then
                  attach(buf)
                else
                  state[lang] = { status = "failed", at = os.time() }
                end
              end
            end
            waiting = {}
          end)
        end, 0)
      end
      local function maybe_install(buf)
        local ft = vim.bo[buf].filetype
        local lang = vim.treesitter.language.get_lang(ft)
        if startup[lang] then
          if not vim.treesitter.highlighter.active[buf] then waiting[buf] = lang end
          return
        end
        if
          not lang
          or not require("config.tool_intent").parser_provisioning(opts.parsers)
          or require("config.settings").get("tools.parsers_on_demand", true) == false
        then
          return
        end
        local s = state[lang]
        if s and not (s.status == "failed" and os.time() - s.at >= RETRY_AFTER) then return end
        if vim.treesitter.language.add(lang) then return end -- already available
        if not require("config.tooling").parsers_ready() then return end
        if not vim.tbl_contains(ts.get_available(), lang) then
          state[lang] = { status = "unavailable", at = os.time() }
          return
        end
        state[lang] = { status = "pending", at = os.time() }
        vim.notify(("Treesitter: installing the %s parser…"):format(lang))
        install({ lang }, function(err, success)
          -- Failed downloads/builds return false without throwing, so
          -- the task's error argument alone does not establish success.
          if err or not success then
            state[lang] = { status = "failed", at = os.time() }
            vim.notify(
              ("Treesitter: %s parser install failed: %s\nRetried on the next %s buffer after %d minutes, or run :TSInstall %s."):format(
                lang,
                tostring(err or "parser download or build failed (see :messages)"),
                ft,
                RETRY_AFTER / 60,
                lang
              ),
              vim.log.levels.WARN
            )
            return
          end
          state[lang] = nil
          for _, b in ipairs(vim.api.nvim_list_bufs()) do
            if
              vim.api.nvim_buf_is_loaded(b)
              and vim.treesitter.language.get_lang(vim.bo[b].filetype) == lang
            then
              attach(b)
            end
          end
        end)
      end

      local function on_filetype(buf)
        attach(buf)
        if not vim.b[buf].big_file then maybe_install(buf) end
      end

      filetype_handler = vim.api.nvim_create_autocmd("FileType", {
        group = vim.api.nvim_create_augroup("user_treesitter", { clear = true }),
        callback = function(args)
          on_filetype(args.buf)
        end,
      })

      -- Sessions can restore filetype and indentexpr without firing FileType.
      -- Prioritize displayed buffers and yield between batches of hidden ones.
      local function restore(buf)
        if not vim.api.nvim_buf_is_loaded(buf) or vim.b[buf].big_file then return end
        local ft = vim.bo[buf].filetype
        if ft == "" then return end
        local active = vim.treesitter.highlighter.active[buf]
        if
          active
          and active.tree:lang() == vim.treesitter.language.get_lang(ft)
          and vim.bo[buf].indentexpr == indentexpr
        then
          return
        end
        on_filetype(buf)
      end

      local restore_generation = 0
      vim.api.nvim_create_autocmd("SessionLoadPost", {
        group = vim.api.nvim_create_augroup("user_treesitter_session", { clear = true }),
        callback = function()
          restore_generation = restore_generation + 1
          local generation = restore_generation
          vim.schedule(function()
            if not current_setup() or generation ~= restore_generation then return end
            local shown, hidden = {}, {}
            for _, win in ipairs(vim.api.nvim_list_wins()) do
              shown[vim.api.nvim_win_get_buf(win)] = true
            end
            for _, buf in ipairs(vim.api.nvim_list_bufs()) do
              if shown[buf] then
                restore(buf)
              elseif vim.api.nvim_buf_is_loaded(buf) then
                hidden[#hidden + 1] = buf
              end
            end
            local next_buf = 1
            local function restore_batch()
              if not current_setup() or generation ~= restore_generation then return end
              local last = math.min(next_buf + 7, #hidden)
              for i = next_buf, last do
                restore(hidden[i])
              end
              next_buf = last + 1
              -- A zero-delay timer returns to the event loop even when Neovim
              -- drains all scheduled callbacks in the current event queue.
              if next_buf <= #hidden then vim.defer_fn(restore_batch, 0) end
            end
            if #hidden > 0 then vim.defer_fn(restore_batch, 0) end
          end)
        end,
      })
    end,
  },

  -- -------------------------------------------------------------------------
  -- nvim-treesitter-textobjects — select, move, swap.
  --
  -- Like nvim-treesitter above, this can't be lazy-loaded reliably on
  -- main: when its require() runs partway through nvim-treesitter's
  -- initialization, the resulting module table is incomplete and
  -- subsequent calls (like setup()) report "attempt to call field 'setup'
  -- (a nil value)". Pinning both to `lazy = false` keeps the load order
  -- predictable and the module tables intact.
  -- -------------------------------------------------------------------------
  {
    "nvim-treesitter/nvim-treesitter-textobjects",
    branch = "main",
    lazy = false,
    dependencies = { "nvim-treesitter/nvim-treesitter" },
    -- Disable Neovim's built-in ftplugin keymaps that might collide with
    -- ours (e.g. some filetypes define `]m` for method navigation). Per
    -- the textobjects README's recommended init block.
    --
    -- IMPORTANT: `vim.g.no_plugin_maps` is a GLOBAL switch — it suppresses
    -- the default keymaps from EVERY built-in ftplugin (Python's `]]`,
    -- Markdown's `]]`/`[[`, etc.), not just the ones that would collide
    -- with textobjects. If some `]m`-style or `]]`-style motion from a
    -- built-in ftplugin stops working, this is why.
    init = function()
      vim.g.no_plugin_maps = true
    end,
    config = function()
      -- Configure global behavior. We pcall the setup so that an unusual
      -- main-branch commit (where setup may not exist) still leaves the
      -- keymaps below working with the helper modules' defaults.
      local ok, mod = pcall(require, "nvim-treesitter-textobjects")
      if ok and type(mod.setup) == "function" then
        mod.setup({
          select = {
            lookahead = true, -- jump forward to nearest match
            include_surrounding_whitespace = false,
          },
          move = {
            set_jumps = true, -- add to <C-o>/<C-i> jumplist
          },
        })
      end

      -- ---- Select textobjects (af / if / ac / ic / aa / ia / al / il / ai / ii) ----
      local select = require("nvim-treesitter-textobjects.select")
      local function map_select(lhs, query, desc)
        vim.keymap.set({ "x", "o" }, lhs, function()
          select.select_textobject(query, "textobjects")
        end, { desc = desc })
      end
      -- stylua: ignore start
      map_select("af", "@function.outer",      "a function")
      map_select("if", "@function.inner",      "inner function")
      map_select("ac", "@class.outer",         "a class")
      map_select("ic", "@class.inner",         "inner class")
      map_select("aa", "@parameter.outer",     "an argument")
      map_select("ia", "@parameter.inner",     "inner argument")
      map_select("al", "@loop.outer",          "a loop")
      map_select("il", "@loop.inner",          "inner loop")
      map_select("ai", "@conditional.outer",   "an if")
      map_select("ii", "@conditional.inner",   "inner if")
      -- stylua: ignore end

      -- ---- Move keymaps (]f / [f / ]k / [k / ]a / [a) ----
      -- ]c / [c are deliberately left to Vim's built-in diff-mode and
      -- to gitsigns' hunk navigation; we use ]k / [k for "class" instead.
      -- ]a / [a DO shadow a built-in: Neovim 0.11 maps them to :next /
      -- :previous (argument list). Kept on purpose — argument-list
      -- navigation is rare here, "next argument" is not — and `:next` /
      -- `:prev` still work as commands.
      local move = require("nvim-treesitter-textobjects.move")
      local function map_move(lhs, fn, query, desc)
        vim.keymap.set({ "n", "x", "o" }, lhs, function()
          fn(query, "textobjects")
        end, { desc = desc })
      end
      -- stylua: ignore start
      map_move("]f", move.goto_next_start,     "@function.outer",  "Next function start")
      map_move("[f", move.goto_previous_start, "@function.outer",  "Previous function start")
      map_move("]k", move.goto_next_start,     "@class.outer",     "Next class start")
      map_move("[k", move.goto_previous_start, "@class.outer",     "Previous class start")
      map_move("]a", move.goto_next_start,     "@parameter.inner", "Next argument")
      map_move("[a", move.goto_previous_start, "@parameter.inner", "Previous argument")
      -- stylua: ignore end

      -- ---- Swap parameters (<leader>cs / <leader>cS) ----
      local swap = require("nvim-treesitter-textobjects.swap")
      vim.keymap.set("n", "<leader>cs", function()
        swap.swap_next("@parameter.inner")
      end, { desc = "Swap parameter forward" })
      vim.keymap.set("n", "<leader>cS", function()
        swap.swap_previous("@parameter.inner")
      end, { desc = "Swap parameter backward" })
    end,
  },

  -- -------------------------------------------------------------------------
  -- treesitter-context — sticky function/class header at the top of
  -- the window while you scroll. Uses native vim.treesitter APIs, so
  -- the master/main split doesn't affect it. Safe to lazy-load on a
  -- buffer event since it only reads from buffers, never installs.
  -- -------------------------------------------------------------------------
  {
    "nvim-treesitter/nvim-treesitter-context",
    event = { "BufReadPost", "BufNewFile" },
    keys = {
      {
        "<leader>cC",
        function()
          require("treesitter-context").go_to_context(vim.v.count1)
        end,
        desc = "Jump to context",
      },
    },
    opts = {
      max_lines = 3, -- never let context grow taller than 3 lines
      multiline_threshold = 1, -- one line per context level (keeps it compact)
      -- Context parses independently of highlighting, so stopping the
      -- highlighter alone does not enforce the large-file opt-out.
      on_attach = function(buf)
        return not vim.b[buf].big_file
      end,
    },
  },
}
