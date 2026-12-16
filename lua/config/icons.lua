-- Share diagnostic symbols across signs, the status line and the buffer
-- line. Keep trailing spaces when callers append text or counts directly.
--
-- Use Nerd Fonts v3 code points written as \u{XXXX}. Some editors and
-- archive tools drop literal private-use glyphs. Supply an ASCII fallback
-- for users who disable icons.

local M = { enabled = require("config.settings").get("ui.icons", true) ~= false }

M.diagnostics = {
  -- stylua: ignore start
  error = "\u{F057} ", -- nf-fa-times_circle
  warn  = "\u{F071} ", -- nf-fa-warning
  info  = "\u{F05A} ", -- nf-fa-info_circle
  hint  = "\u{F0336} ", -- nf-md-lightbulb_outline
  -- stylua: ignore end
}

-- lualine `diff` symbols.
M.git = {
  -- stylua: ignore start
  added    = "\u{F0FE} ", -- nf-fa-plus_square
  modified = "\u{F14B} ", -- nf-fa-pencil_square
  removed  = "\u{F146} ", -- nf-fa-minus_square
  -- stylua: ignore end
}

M.misc = {
  -- stylua: ignore start
  git_delete = "\u{F0DA}", -- nf-fa-caret_right (gitsigns delete/topdelete)
  pl_left    = "\u{E0B0}", -- nf-pl-left_hard_divider (lualine)
  pl_right   = "\u{E0B2}", -- nf-pl-right_hard_divider (lualine)
  search     = "\u{F002}", -- nf-fa-search (telescope prompt)
  recording  = "\u{F111}", -- nf-fa-circle (lualine macro indicator)
  fold       = "\u{F0042}", -- nf-md-arrow_bottom_left (ufo fold suffix)
  -- stylua: ignore end
}

-- These fallbacks use ordinary ASCII, so diagnostic and fold information
-- stays visible in terminals without a patched font.
if not M.enabled then
  M.diagnostics = { error = "E ", warn = "W ", info = "I ", hint = "H " }
  M.git = { added = "+ ", modified = "~ ", removed = "- " }
  M.misc =
    { git_delete = ">", pl_left = "", pl_right = "", search = ">", recording = "REC", fold = "+" }
end

-- Keyed-by-severity variant for vim.diagnostic.config's signs.text,
-- derived from the same table so it can't drift.
function M.diagnostic_signs()
  return {
    -- stylua: ignore start
    [vim.diagnostic.severity.ERROR] = M.diagnostics.error,
    [vim.diagnostic.severity.WARN]  = M.diagnostics.warn,
    [vim.diagnostic.severity.HINT]  = M.diagnostics.hint,
    [vim.diagnostic.severity.INFO]  = M.diagnostics.info,
    -- stylua: ignore end
  }
end

return M
