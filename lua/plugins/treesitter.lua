-- Load the parser manager and text objects at startup. They use matching
-- main branches and need predictable setup order. The manager handles
-- downloads and compilation. Our FileType handler attaches highlighting
-- and indentation to each eligible buffer.
--
-- PARSERS is the default startup list. Builds run in the background and
-- require the tree-sitter CLI and a C compiler. See config.tooling for
-- the exact requirements and config.tool_intent for local overrides.
--
-- Include doxygen explicitly. The C and C++ queries use it inside comments
-- such as /// @param. There is no standalone file to trigger installation.
local PARSERS = {
  "bash",
  "c",
  "cpp",
  "css",
  "diff",
  "dockerfile",
  "doxygen",
  -- Short Git editor sessions can end before an on-demand build finishes.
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

-- Scheme gets syntax highlighting here. Language servers and formatters
-- are configured separately. The pinned parser registry has no jsonc
-- entry, so JSON with comments uses Neovim's syntax highlighting.

-- Neovim 0.13.0 can load its bundled Vim parser before the new grammar
-- finishes building. Check each plugin's query on use so highlighting
-- and other languages keep working even when builds are disabled.
local function query_ready(buf, group)
  if vim.bo[buf].filetype ~= "vim" then return true end
  local ok, query = pcall(vim.treesitter.query.get, "vim", group)
  if ok and query then return true end
  vim.notify_once(
    "Vimscript context and text objects need a matching parser. Run :TSInstall! vim and restart Neovim.",
    vim.log.levels.WARN
  )
  return false
end

-- Neovim caches only existing directories when it first searches runtimepath.
-- The installer creates data/site just after User TSUpdate, before yielding
-- to build a parser. Completion also fires this event without installing.
local function watch_first_install(group)
  local site = vim.fs.joinpath(vim.fn.stdpath("data"), "site")
  for _, path in ipairs(vim.api.nvim_list_runtime_paths()) do
    if vim.fs.normalize(path, { plain = true }) == site then return end
  end
  local id
  id = vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "TSUpdate",
    callback = vim.schedule_wrap(function()
      if vim.fn.isdirectory(site) == 0 or #vim.api.nvim_get_autocmds({ id = id }) == 0 then
        return
      end
      -- Refresh once without changing the order, escaping or custom globs.
      -- A queued callback from a previous setup must leave its replacement alone.
      vim.api.nvim_del_autocmd(id)
      vim.go.rtp = vim.go.rtp
    end),
  })
end

return {
  -- -------------------------------------------------------------------------
  -- Install the selected parsers and attach them on file open or restore.
  -- -------------------------------------------------------------------------
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false, -- register FileType before opening the first buffer
    build = function(plugin)
      local parsers = plugin and require("config.plugin_spec").options(plugin).parsers
        or require("config.tool_intent").option("parsers", PARSERS)
      if
        require("config.tool_intent").parser_provisioning(parsers)
        and require("config.tooling").parsers_ready()
      then
        vim.cmd.TSUpdate()
      end
    end,
    -- Both config() and the offline installation check read this list.
    -- The plugin's setup() receives its own defaults below.
    opts = { parsers = require("config.tool_intent").option("parsers", PARSERS) },
    config = function(_, opts)
      local ts = require("nvim-treesitter")
      ts.setup()

      -- A parser may still be installing. Highlighting and indentation
      -- have independent queries, so try each even when the other fails.
      local indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
      local cpp_indentexpr = "v:lua.require'config.cpp_indent'.indentexpr()"
      local function expression(buf)
        return vim.bo[buf].filetype == "cpp" and cpp_indentexpr or indentexpr
      end

      local function attach(buf, lang)
        pcall(vim.treesitter.start, buf, lang)
        local ok, indents = pcall(vim.treesitter.query.get, lang, "indents")
        if not ok or not indents then return end
        local wanted, current = expression(buf), vim.bo[buf].indentexpr
        -- A delayed install or session restore can follow a custom indenter.
        if wanted == cpp_indentexpr and current ~= "" and current ~= indentexpr then return end
        vim.bo[buf].indentexpr = wanted
      end

      -- Recheck the buffer after an asynchronous parser installation.
      local function uses_language(buf, lang)
        return vim.api.nvim_buf_is_loaded(buf)
          and not vim.b[buf].big_file
          and vim.treesitter.language.get_lang(vim.bo[buf].filetype) == lang
      end

      -- A config reload replaces the FileType handler. Ignore completions
      -- from the previous setup to avoid attaching a parser twice.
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
      -- Track buffers opened during startup so FileType can wait for the
      -- shared installation. The installer reports one result for the batch,
      -- so check each language before attaching it to a waiting buffer.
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
              if uses_language(buf, lang) then
                if vim.treesitter.language.add(lang) then
                  attach(buf, lang)
                else
                  state[lang] = { status = "failed", at = os.time() }
                end
              end
            end
            waiting = {}
          end)
        end, 0)
      end
      -- Filetype aliases share one install per language. A failed build
      -- can retry on the next file after RETRY_AFTER seconds. A missing
      -- tool can retry immediately once it is on PATH. To keep only the
      -- startup list, set tools.parsers_on_demand to false.
      local function maybe_install(buf, ft, lang)
        if startup[lang] then
          if not vim.treesitter.highlighter.active[buf] then waiting[buf] = lang end
          return
        end
        if
          not require("config.tool_intent").parser_provisioning(opts.parsers)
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
            if uses_language(b, lang) then attach(b, lang) end
          end
        end)
      end

      local function on_filetype(buf, restoring)
        if not vim.api.nvim_buf_is_loaded(buf) then return end
        local ft = vim.bo[buf].filetype
        -- Rereads can keep an indenter from the previous FileType. Release
        -- only our expressions, including one restored from a session.
        local current = vim.bo[buf].indentexpr
        if vim.b[buf].big_file then
          if current == indentexpr or current == cpp_indentexpr then vim.bo[buf].indentexpr = "" end
          return
        end
        -- The runtime cpp indent script only resets 'cindent' on FileType.
        if ft ~= "cpp" and current == cpp_indentexpr then vim.bo[buf].indentexpr = "" end
        local lang = vim.treesitter.language.get_lang(ft)
        if not lang then return end
        if restoring then
          local active = vim.treesitter.highlighter.active[buf]
          if
            active
            and active.tree:lang() == lang
            and vim.bo[buf].indentexpr == expression(buf)
          then
            return
          end
        end
        attach(buf, lang)
        maybe_install(buf, ft, lang)
      end

      local group = require("config.util").augroup("treesitter")
      watch_first_install(group)
      filetype_handler = vim.api.nvim_create_autocmd("FileType", {
        group = group,
        callback = function(args)
          on_filetype(args.buf)
        end,
      })

      -- Sessions can restore filetype and indentexpr without firing FileType.
      -- Prioritize displayed buffers and yield between batches of hidden ones.
      local restore_generation = 0
      vim.api.nvim_create_autocmd("SessionLoadPost", {
        group = require("config.util").augroup("treesitter_session"),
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
                on_filetype(buf, true)
              elseif vim.api.nvim_buf_is_loaded(buf) then
                hidden[#hidden + 1] = buf
              end
            end
            local next_buf = 1
            local function restore_batch()
              if not current_setup() or generation ~= restore_generation then return end
              local last = math.min(next_buf + 7, #hidden)
              for i = next_buf, last do
                on_filetype(hidden[i], true)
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
  -- Register text objects before the first buffer opens. Queries use the
  -- parser attached to the current buffer when a mapping runs.
  -- -------------------------------------------------------------------------
  {
    "nvim-treesitter/nvim-treesitter-textobjects",
    branch = "main",
    lazy = false,
    dependencies = { "nvim-treesitter/nvim-treesitter" },
    -- Avoid filetype shortcuts overriding the motions below. This flag
    -- also disables unrelated defaults in filetype plugins that honor it,
    -- including some section jumps using ]] and [[.
    init = function()
      vim.g.no_plugin_maps = true
    end,
    config = function()
      -- Without lookahead, yai before an if block silently selects nothing.
      require("nvim-treesitter-textobjects").setup({
        select = { lookahead = true, include_surrounding_whitespace = false },
        move = { set_jumps = true },
      })

      -- ---- Select textobjects (af / if / ac / ic / aa / ia / al / il / ai / ii) ----
      local select = require("nvim-treesitter-textobjects.select")
      local function map_select(lhs, query, desc)
        vim.keymap.set({ "x", "o" }, lhs, function()
          if not query_ready(0, "textobjects") then return end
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
      -- Leave ]c and [c to diff windows and Gitsigns. Use ]k and [k for
      -- classes. The ]a and [a motions target syntax arguments, leaving
      -- :next and :prev for the file argument list.
      local move = require("nvim-treesitter-textobjects.move")
      local function map_move(lhs, fn, query, desc)
        vim.keymap.set({ "n", "x", "o" }, lhs, function()
          if not query_ready(0, "textobjects") then return end
          -- Without a parser the motion plugin scores an empty range as
          -- a match. Ask Neovim on each keypress so a new parser or a
          -- filetype change takes effect without reopening the buffer.
          if not vim.treesitter.get_parser(0) then return end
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
        -- A LOCAL merge pane can share this buffer with an editing tab.
        -- Leave the map itself alone so user overrides and other tabs survive.
        local review = package.loaded["config.git_review"]
        if review and review.side_prefix() then return review.show_sides() end
        if not query_ready(0, "textobjects") then return end
        swap.swap_next("@parameter.inner")
      end, { desc = "Swap parameter forward outside merge panes" })
      vim.keymap.set("n", "<leader>cS", function()
        if not query_ready(0, "textobjects") then return end
        swap.swap_previous("@parameter.inner")
      end, { desc = "Swap parameter backward" })
    end,
  },

  -- -------------------------------------------------------------------------
  -- Tree-sitter context keeps the enclosing function or class header
  -- visible while scrolling. It can load on buffer access because the
  -- parser manager handles installation separately.
  -- -------------------------------------------------------------------------
  {
    "nvim-treesitter/nvim-treesitter-context",
    event = { "BufReadPost", "BufNewFile" },
    keys = {
      {
        "<leader>cC",
        function()
          if not query_ready(0, "context") then return end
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
        return not vim.b[buf].big_file and query_ready(buf, "context")
      end,
    },
  },
}
