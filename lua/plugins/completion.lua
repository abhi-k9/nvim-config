-- Blink provides the completion menu and signature help. Leave Neovim's
-- 'autocomplete' off to prevent a second menu. The helpers below adapt
-- native snippets and command-line completion before the plugin spec.

-- Neovim 0.13 can reject a default containing both text and a nested
-- placeholder, such as an optional argument in Python's assertEqual snippet.
-- Try the original first. On a parse error, retry with a single tab stop
-- that lets the user remove the entire optional argument.
local function expand_native(body)
  local ok, err = pcall(vim.snippet.expand, body)
  if ok then return end
  if tostring(err):find("snippet parsing failed", 1, true) and not body:find("\\", 1, true) then
    -- Count references once, including defaults, choices and transforms.
    -- Flattening a shared stop would silently unlink it. Stop 0 controls
    -- the final cursor position even when it occurs only once.
    local uses = {}
    for digits in body:gmatch("%${?(%d+)") do
      local index = tonumber(digits)
      uses[index] = (uses[index] or 0) + 1
    end
    local flat = body:gsub(
      "(%${%d+:[^${}]*)%${(%d+):([^${}]*)}([^${}]*})",
      function(prefix, id, text, suffix)
        local index = tonumber(id)
        if index == 0 or uses[index] ~= 1 then return end
        return prefix .. text .. suffix
      end
    )
    if flat ~= body then return vim.snippet.expand(flat) end
  end
  error(err, 0)
end

-- Completing :! or a shell filter can scan every executable on PATH.
-- Skip that work while typing. cmdline_tab() still offers native completion
-- on demand, which avoids stalls on Windows machines with long paths.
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
    version = "*", -- select release tags; lazy-lock.json records the exact revision
    config = function(plugin, opts)
      if vim.g.nvim_offline then
        -- Blink checks for a manual build before honoring download=false.
        -- The kit verifies and stages that build. Older seeds without one
        -- can always complete using the bundled Lua matcher.
        local fuzzy = vim.deepcopy(opts.fuzzy or {})
        fuzzy.prebuilt_binaries = { download = false }
        local marker = vim.fs.joinpath(plugin.dir, "target", "release", "version")
        if
          vim.fn.executable("git") == 0
          or vim.fn.filereadable(marker) == 0
          or #(vim.fn.readfile(marker, "", 1)[1] or "") ~= 40
        then
          fuzzy.implementation = "lua"
        elseif fuzzy.implementation ~= "lua" then
          fuzzy.implementation = "prefer_rust"
        end
        opts = vim.tbl_extend("force", opts, { fuzzy = fuzzy })
      end
      if opts.snippets and opts.snippets.preset == "default" and opts.snippets.expand == nil then
        opts.snippets.expand = expand_native
      end
      require("blink.cmp").setup(opts)
      label_tabs(opts)
    end,
    event = { "InsertEnter", "CmdlineEnter" },
    -- Blink reads VS Code collections from the runtime path on first use.
    -- Neogen and completion share Neovim's active snippet and tab stops.
    dependencies = { "rafamadriz/friendly-snippets" },
    opts = {
      -- Some terminals intercept Ctrl-Space. Ctrl-N and Ctrl-P open a closed
      -- menu or move through an open one. Selection previews text until Ctrl-Y
      -- accepts it. Leave Ctrl-K for digraphs since signatures open automatically.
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
        -- Blink loads all default providers. Add lazydev only in Lua buffers
        -- so completion elsewhere never loads the Lua libraries.
        per_filetype = {
          lua = function()
            -- Its Lua FileType hook loads the optional provider when installed.
            if package.loaded.lazydev then return { inherit_defaults = true, "lazydev" } end
            return { inherit_defaults = true }
          end,
        },
        providers = {
          -- Rank Neovim API and require() suggestions above buffer words.
          lazydev = {
            name = "LazyDev",
            module = "lazydev.integrations.blink",
            score_offset = 100,
          },
        },
      },

      snippets = { preset = "default" }, -- vim.snippet

      -- Use the same source selection for automatic suggestions and Tab.
      cmdline = {
        sources = cmdline_sources,
        keymap = {
          preset = "cmdline",
          ["<Tab>"] = { next_item, "fallback" },
          ["<S-Tab>"] = { previous_item, "fallback" },
        },
      },

      -- Use Lua when download or checksum tools are missing. Otherwise
      -- Blink tries its native matcher and reports any download failures.
      fuzzy = {
        implementation = vim.g.nvim_offline and "prefer_rust"
          or require("config.tooling").blink_implementation(),
      },
    },
    -- Let local specs append sources without replacing the defaults.
    opts_extend = { "sources.default" },
  },
}
