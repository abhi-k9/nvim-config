-- UFO computes fold ranges for the current buffer. For the initial fold
-- level and column, see config.options. To change which folds reopen when
-- you revisit a file, see the native view handling in config.autocmds.folds.
--
-- These filetype overrides take precedence over the normal provider order.
-- An empty string disables UFO for that filetype.
local FT_PROVIDER = {
  -- stylua: ignore start
  vim    = "indent",
  python = { "indent" },
  git    = "",
  -- stylua: ignore end
}

-- Cache successful fold queries by parser language so filetype aliases
-- share them. Retry misses because a background install may finish later.
local has_ts_folds_cache = {}
local function has_ts_folds(bufnr, ft)
  local lang = vim.treesitter.language.get_lang(ft)
  if not lang then return false end
  if has_ts_folds_cache[lang] then return true end
  -- get_parser returns nil on a missing parser. Invalid queries can throw.
  if not vim.treesitter.get_parser(bufnr, lang) then return false end
  local okq, query = pcall(vim.treesitter.query.get, lang, "folds")
  local result = okq and query ~= nil
  if result then has_ts_folds_cache[lang] = true end
  return result
end

return {
  "abhi-k9/nvim-ufo",
  event = { "BufReadPost", "BufNewFile" },
  keys = {
    -- stylua: ignore start
    { "zR", function() require("ufo").openAllFolds() end,  desc = "Open all folds" },
    { "zM", function() require("ufo").closeAllFolds() end, desc = "Close all folds" },
    { "zr", function() require("ufo").openFoldsExceptKinds() end, desc = "Open folds (all by default)" },
    { "K",  function()
        -- Try a fold preview, then LSP hover. Preserve the count when
        -- falling back to Neovim's built-in K and the buffer's 'keywordprg'.
        if require("ufo").peekFoldedLinesUnderCursor() then return end
        if next(vim.lsp.get_clients({ bufnr = 0, method = "textDocument/hover" })) then
          vim.lsp.buf.hover()
        else
          vim.cmd("normal! " .. (vim.v.count > 0 and vim.v.count or "") .. "K")
        end
      end, desc = "Peek fold / hover / keywordprg" },
    -- stylua: ignore end
  },
  opts = {
    open_fold_hl_timeout = 0, -- no animation on unfold

    -- Return provider names only. UFO runs them in order and handles
    -- asynchronous results and cancellation. Skip special and large buffers.
    provider_selector = function(bufnr, filetype, buftype)
      if buftype ~= "" or vim.b[bufnr].big_file then return "" end
      if FT_PROVIDER[filetype] ~= nil then return FT_PROVIDER[filetype] end
      return has_ts_folds(bufnr, filetype) and { "lsp", "treesitter" } or { "lsp", "indent" }
    end,

    -- Reserve display cells for the hidden line count before truncating the
    -- first line. A glyph can occupy more than one screen column.
    fold_virt_text_handler = function(virtText, lnum, endLnum, width, truncate)
      local icon = require("config.icons").misc.fold
      local count = tostring(endLnum - lnum)
      local suffix = " " .. icon .. " " .. count .. " "
      local available = width - vim.fn.strdisplaywidth(suffix)
      if available < 0 then
        -- Never show a partial line count in a very narrow split.
        return { { width >= #count and count or truncate(icon, width), "MoreMsg" } }
      end

      local result, used = {}, 0
      for _, chunk in ipairs(virtText) do
        if used == available then break end
        -- Highlight boundaries can split a line before a tab. UFO's
        -- truncator and strdisplaywidth both need the starting column.
        local size = vim.fn.strdisplaywidth(chunk[1], used)
        if used + size > available then
          local text = truncate(chunk[1], available - used, used)
          table.insert(result, { text, chunk[2] })
          local gap = available - used - vim.fn.strdisplaywidth(text, used)
          suffix = suffix .. (" "):rep(math.max(0, gap))
          break
        end
        table.insert(result, chunk)
        used = used + size
      end
      table.insert(result, { suffix, "MoreMsg" })
      return result
    end,
  },
}
