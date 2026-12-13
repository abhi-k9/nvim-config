-- lua/plugins/completion.lua
--
-- blink.cmp combines LSP, snippets, paths, buffers and lazydev in one
-- menu with signature help and optional Rust fuzzy matching. Leave
-- Neovim's 'autocomplete' off to avoid competing menus.

-- Neovim 0.13 rejects mixed text and a nested placeholder in a default,
-- e.g. the optional ", 'message'" argument in Python's assertEqual snippet.
-- Try the original first. Only on a parse failure can we safely retry, with
-- the entire optional argument selected as one removable native stop.
local function expand_native(body)
  local ok, err = pcall(vim.snippet.expand, body)
  if ok then return end
  if tostring(err):find("snippet parsing failed", 1, true) and not body:find("\\", 1, true) then
    local flat = body:gsub(
      "(%${%d+:[^${}]*)%${(%d+):([^${}]*)}([^${}]*})",
      function(prefix, id, text, suffix)
        -- A mirrored tabstop must keep its original value and linkage.
        if body:find("%$" .. id .. "%f[%D]") or body:find("${" .. id .. "}", 1, true) then
          return
        end
        return prefix .. text .. suffix
      end
    )
    if flat ~= body then return vim.snippet.expand(flat) end
  end
  error(err, 0)
end

local function cmdline_sources()
  local mode = vim.fn.getcmdtype()
  if mode == "/" or mode == "?" then return { "buffer" } end
  if mode == ":" or mode == "@" then
    if
      vim.fn.getcmdcompltype() ~= "shellcmd" and not vim.fn.getcmdline():match("^%s*[%%%d,%.%$;]*!")
    then
      return { "cmdline" }
    end
  end
  return {}
end

local function cmdline_tab(backward)
  return function(cmp)
    -- Blink claims a manual show immediately, even when there are no sources.
    -- Let the mapping reach native wildmenu before asking Blink to show.
    if #cmdline_sources() == 0 then
      local mode = vim.fn.getcmdtype()
      if mode ~= ":" and mode ~= "@" then return end
      -- A mapped Tab inserts a literal tab. CTRL-Z invokes wildmode from a mapping.
      local key = backward and vim.fn.wildmenumode() == 1 and "<C-p>" or "<C-z>"
      vim.api.nvim_feedkeys(vim.keycode(key), "in", false)
      return true
    end
    if
      cmp.show_and_insert_or_accept_single(backward and { initial_selected_item_idx = -1 } or nil)
    then
      return true
    end
    if backward then return cmp.select_prev() end
    return cmp.select_next()
  end
end

local next_item, previous_item = cmdline_tab(false), cmdline_tab(true)

-- Blink generates "<Custom Fn>" for Lua actions. Preserve its expression
-- callbacks and fallback flags, and label only the two actions we supply.
local function label_tabs(opts)
  local cmdline = opts.cmdline or {}
  local keys = cmdline.keymap or {}
  if cmdline.enabled == false then return end
  local labels = {}
  if type(keys["<Tab>"]) == "table" and keys["<Tab>"][1] == next_item then
    labels[vim.keycode("<Tab>")] = "Complete or select next suggestion"
  end
  if type(keys["<S-Tab>"]) == "table" and keys["<S-Tab>"][1] == previous_item then
    labels[vim.keycode("<S-Tab>")] = "Complete or select previous suggestion"
  end
  if not next(labels) then return end

  local function apply()
    local ready = false
    for _, map in ipairs(vim.api.nvim_get_keymap("c")) do
      if map.desc and vim.startswith(map.desc, "blink.cmp: ") then
        ready = true
        local label = labels[map.lhsraw]
        if label and map.desc == "blink.cmp: <Custom Fn>" and map.callback then
          map.desc = "blink.cmp: " .. label
          vim.fn.mapset(map)
        end
      end
    end
    return ready
  end
  -- Blink installs mappings asynchronously after checking the matcher.
  -- Retire this listener at the first idle point or prompt with maps.
  if not apply() then
    vim.api.nvim_create_autocmd({ "SafeState", "CmdlineEnter" }, {
      group = vim.api.nvim_create_augroup("user_blink_labels", { clear = true }),
      callback = apply,
    })
  end
end

return {
  {
    "saghen/blink.cmp",
    config = function(_, opts)
      if opts.snippets and opts.snippets.preset == "default" and opts.snippets.expand == nil then
        opts.snippets.expand = expand_native
      end
      require("blink.cmp").setup(opts)
      label_tabs(opts)
    end,
    version = "*", -- select release tags; lazy-lock.json records the exact revision
    event = { "InsertEnter", "CmdlineEnter" },
    -- Blink reads VS Code collections from the runtime path on first use.
    -- Neogen and completion share Neovim's active snippet and tab stops.
    dependencies = { "rafamadriz/friendly-snippets" },
    opts = {
      -- ----------------------------------------------------------------
      -- Keymap preset. "default" = <C-Space> trigger, <C-n>/<C-p> (or
      -- <Up>/<Down>) to select, <C-y> accept, <C-e> cancel/dismiss,
      -- <Tab> snippet jump. Other presets: "super-tab" (Tab accepts the
      -- highlighted item), "enter" (Enter accepts; Tab still jumps snippets).
      --
      -- <C-Space> is kept, but terminal/multiplexer or OS shortcuts may
      -- intercept it. Legacy terminals normally encode it as NUL (<C-@>),
      -- not bare Space; extended keyboard protocols can encode it explicitly.
      -- C-n/C-p provide an alternative when the key never reaches Neovim.
      --
      -- So we ALSO make <C-n>/<C-p> open the menu, not merely navigate it:
      -- those keys are transmitted cleanly by every terminal. Putting "show"
      -- first means a closed menu opens on the first press (nothing is
      -- inserted — the highlighted item only previews via ghost_text until you
      -- <C-y>); once the menu is open "show" is a no-op so the press falls to
      -- select_next/prev and moves the selection. (The default preset's
      -- <C-n> = { select_next, fallback_to_mappings } does nothing on a
      -- closed menu.) One of the two always handles the key, so native
      -- i_CTRL-N / i_CTRL-P keyword completion is only reached where blink
      -- is disabled.
      --
      -- <C-k> = false drops the preset's insert-mode signature toggle, so
      -- <C-k> stays Vim's digraph key (the signature popup opens by itself).
      -- ----------------------------------------------------------------
      keymap = {
        preset = "default",
        ["<C-n>"] = { "show", "select_next" },
        ["<C-p>"] = { "show", "select_prev" },
        ["<C-k>"] = false,
      },

      appearance = {
        nerd_font_variant = "mono", -- pick "normal" if your icons look squashed
      },

      completion = {
        list = { selection = { auto_insert = false } }, -- preview until explicitly accepted
        documentation = {
          auto_show = true,
          auto_show_delay_ms = 200,
        },
        menu = {
          draw = {
            treesitter = { "lsp" }, -- syntax-highlight item kinds via treesitter
          },
        },
        ghost_text = { enabled = true }, -- inline preview of the highlighted completion
      },

      signature = { enabled = true }, -- function signature popup while typing args

      sources = {
        default = { "lsp", "path", "snippets", "buffer" },
        -- Lua buffers add lazydev to the defaults. Listed per filetype, not
        -- in `default`: blink requires every listed source's module when
        -- sources are set up, which would load lazydev in every filetype.
        per_filetype = {
          lua = function()
            -- Its Lua FileType hook loads the optional provider when installed.
            if package.loaded.lazydev then return { inherit_defaults = true, "lazydev" } end
            return { inherit_defaults = true }
          end,
        },
        providers = {
          -- lazydev.nvim's blink source (the plugin spec itself lives in
          -- lua/plugins/lazydev.lua). It surfaces module-path completions for
          -- `require("…")` and the `vim.*` API in Lua config buffers. The high
          -- score_offset floats these above the buffer/LSP items when they
          -- apply.
          lazydev = {
            name = "LazyDev",
            module = "lazydev.integrations.blink",
            score_offset = 100,
          },
        },
      },

      snippets = { preset = "default" }, -- vim.snippet

      -- Command-line completion. Mirrors blink's default source routing, but
      -- SKIPS completion for shell/filter commands (:!cmd, :%!cmd, :3,7!cmd,
      -- :'<,'>!cmd). Those use Neovim's "shellcmd" completion, which
      -- enumerates every executable on $PATH — a multi-second, UI-blocking
      -- scan on Windows' large PATH, and blink fires it the instant you type
      -- "!" (which it lists as a cmdline trigger char). Result was a hang
      -- right after ":!". Native wildmenu (<Tab>) still completes shell
      -- commands on demand if you ever want it.
      cmdline = {
        sources = cmdline_sources,
        keymap = {
          preset = "cmdline",
          ["<Tab>"] = { next_item, "fallback" },
          ["<S-Tab>"] = { previous_item, "fallback" },
        },
      },

      -- Fuzzy matcher: blink ships a Rust implementation that is much
      -- faster than the Lua fallback. The binary is downloaded by
      -- `version = "*"`. Missing download/checksum tools select Lua quietly;
      -- failures with those tools present retain Blink's normal warnings.
      fuzzy = { implementation = require("config.tooling").blink_implementation() },
    },
    -- Lets another spec fragment for blink.cmp APPEND to sources.default
    -- instead of replacing it (lazy.nvim list-merge).
    opts_extend = { "sources.default" },
  },
}
