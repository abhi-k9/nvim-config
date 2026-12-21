-- Which-key labels shortcut groups and shows available continuations
-- when the user pauses. Register actions in the relevant plugin spec or
-- config/keymaps.lua. Keep presentation and contextual help here.
-- The fork schedules Visual and operator-pending reads after ModeChanged
-- so statusline handlers can run without a second host-side trigger.

local icon_options = { mappings = require("config.settings").get("ui.icons", true) ~= false }

-- Buffer-local F1 mappings supplied by a plugin take precedence over this
-- normal-mode fallback. Prompts and running terminal programs keep their keys.
local function context_keymaps()
  local maps = require("config.mapping_owner").actions(vim.api.nvim_buf_get_keymap(0, "n"))
  if #maps == 0 then
    vim.cmd.help()
    return
  end
  local ok, which_key = pcall(require, "which-key")
  if ok and type(which_key) == "table" and type(which_key.show) == "function" then
    which_key.show({ global = false })
  else
    vim.cmd.help()
  end
end

if not icon_options.mappings then
  icon_options.keys = {}
  for _, key in ipairs({
    "Up",
    "Down",
    "Left",
    "Right",
    "C",
    "M",
    "D",
    "S",
    "CR",
    "Esc",
    "ScrollWheelDown",
    "ScrollWheelUp",
    "NL",
    "BS",
    "Space",
    "Tab",
  }) do
    icon_options.keys[key] = key .. " "
  end
  for number = 1, 12 do
    icon_options.keys["F" .. number] = "F" .. number
  end
end

return {
  "abhi-k9/which-key.nvim",
  event = "VeryLazy",
  opts = {
    icons = icon_options,
    -- A static entry would override the guarded choices in expand().
    filter = function(map)
      local review = package.loaded["config.git_review"]
      return not (review and review.is_side(map))
    end,
    layout = { width = { min = 20, max = 36 } },
    replace = {
      desc = {
        -- Retain which-key's cleanup of command RHS fallbacks.
        { "<Plug>%(?(.*)%)?", "%1" },
        { "^%+", "" },
        { "<[cC]md>", "" },
        { "<[cC][rR]>", "" },
        { "<[sS]ilent>", "" },
        { "^lua%s+", "" },
        { "^call%s+", "" },
        { "^:%s*", "" },
        { "^telescope|", "" },
        { " %(scrolls bufferline%)$", "" },
        { " %(right%-click menu%)$", "" },
        { " %(jump exec to cursor%)$", "" },
        { " %(condition / hit count%)$", "" },
        { " %(no break, just print%)$", "" },
        { " %(first thread; no picker%)$", " first thread" },
        { " %(VS F%d+%)$", "" },
        { "word under cursor", "cursor word" },
        -- The fv group already identifies the filename-first profile.
        { " %(filename first%)$", "" },
        { "^Previous ", "Prev " },
        -- Blink calls these objects "scope" even beside syntax selections.
        { "^Object scope$", "Indent block" },
        { "^Object scope with border$", "Indent block with borders" },
        -- Keep action names intact in help and search. These substitutions
        -- apply only to the rendered cells, including two-column layouts.
        {
          "^Swap parameter forward outside merge panes$",
          function()
            local review = package.loaded["config.git_review"]
            if review and review.side_prefix() then return "Replace entire result" end
            return "Swap parameter forward"
          end,
        },
        {
          "^Replace the MERGED buffer with the entire (%u+) side.*$",
          "Replace entire file with %1",
        },
        { "^Choose the (%u+) version of a conflict for the whole file$", "All conflicts: %1" },
        { "^Choose the (%u+) version of a conflict$", "This conflict: %1" },
        { "^Choose all the versions of a conflict for the whole file$", "All conflicts: combine" },
        { "^Choose all the versions of a conflict$", "This conflict: combine" },
        { "^Exception breakpoints %(toggle filters%)$", "Exception filters" },
        { "^Select or manage breakpoint profiles$", "Breakpoint profiles" },
        { "^Use previous breakpoint profile$", "Prev breakpoint profile" },
        { "^Use Default breakpoint profile$", "Default profile" },
        { "^List saved breakpoints in the active profile$", "Saved breakpoints" },
        { "^Clear breakpoints in the active profile$", "Clear profile breakpoints" },
        { "^Toggle diagnostic virtual text / lines$", "Diagnostic text / lines" },
        { "^Toggle DAP UI auto%-close on exit$", "Auto-close DAP UI" },
        { "^Search keymaps by key or action$", "Search keymaps" },
        { "^LSP references, definitions and implementations$", "LSP refs / defs / impl" },
      },
    },
    preset = "modern", -- modern | classic | helix
    -- Prefix labels are shared by global and plugin-specific mappings.
    spec = {
      { "<leader>b", group = "buffer" },
      { "<leader>c", group = "code" },
      {
        "<leader>cs",
        expand = function()
          local review = package.loaded["config.git_review"]
          return review and review.side_choices() or {}
        end,
      },
      { "<leader>d", group = "debug" },
      { "<leader>f", group = "find" },
      { "<leader>fv", group = "filename first" },
      { "<leader>g", group = "git / review" },
      { "<leader>l", group = "lsp" },
      { "<leader>s", group = "search/replace" },
      { "<leader>t", group = "terminal" },
      { "<leader>w", group = "window/session" },
      -- stylua: ignore start
      { "<leader>x", group = "diagnostics/trouble" },
      { "[",         group = "prev" },
      { "]",         group = "next" },
      { "g",         group = "goto" },
      { "gz",        group = "surround" },
      -- stylua: ignore end
    },
  },
  keys = {
    -- Show live buffer-local keymaps; native plugin help may override F1.
    { "<F1>", context_keymaps, mode = "n", desc = "Context keymaps (F1)" },
    {
      "<leader>?",
      context_keymaps,
      mode = "n",
      desc = "Buffer keymaps",
    },
  },
}
