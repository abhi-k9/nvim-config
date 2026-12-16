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
  dependencies = { "kevinhwang91/promise-async" },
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

    -- Skip special and large buffers. For ordinary files without an override,
    -- try the language server first. Fall back to Tree-sitter when its fold
    -- query is available, otherwise use indentation.
    provider_selector = function(bufnr, filetype, buftype)
      if buftype ~= "" or vim.b[bufnr].big_file then return "" end
      if FT_PROVIDER[filetype] ~= nil then return FT_PROVIDER[filetype] end
      return has_ts_folds(bufnr, filetype) and { "lsp", "treesitter" } or { "lsp", "indent" }
    end,

    -- Reserve display cells for the hidden line count before truncating the
    -- first line. A glyph can occupy more than one screen column.
    fold_virt_text_handler = function(virtText, lnum, endLnum, width, truncate)
      local newVirtText = {}
      local suffix = (" " .. require("config.icons").misc.fold .. " %d "):format(endLnum - lnum)
      local sufWidth = vim.fn.strdisplaywidth(suffix)
      local targetWidth = width - sufWidth
      local curWidth = 0
      for _, chunk in ipairs(virtText) do
        local chunkText = chunk[1]
        local chunkWidth = vim.fn.strdisplaywidth(chunkText)
        if targetWidth > curWidth + chunkWidth then
          table.insert(newVirtText, chunk)
        else
          chunkText = truncate(chunkText, targetWidth - curWidth)
          table.insert(newVirtText, { chunkText, chunk[2] })
          chunkWidth = vim.fn.strdisplaywidth(chunkText)
          if curWidth + chunkWidth < targetWidth then
            suffix = suffix .. (" "):rep(targetWidth - curWidth - chunkWidth)
          end
          break
        end
        curWidth = curWidth + chunkWidth
      end
      table.insert(newVirtText, { suffix, "MoreMsg" })
      return newVirtText
    end,
  },
}
