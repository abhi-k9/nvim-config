-- mini.splitjoin owns bracket matching, indentation and the edit. Its Lua
-- patterns cannot distinguish a template comma from an argument separator,
-- or a comment from code. Decline suspect lines instead of parsing C++ here.
local function safe(positions)
  if #positions == 0 then return positions end
  local ft = vim.bo.filetype
  local cpp = vim.tbl_contains(require("config.tool_intent").clangd_filetypes, ft)
  for _, line in ipairs(vim.fn.getline(positions[1].line, positions[#positions].line)) do
    if
      (cpp and (line:find("[<>]") or line:find("//") or line:find("/%*")))
      or (ft == "lua" and line:find("%-%-"))
      or (ft == "python" and line:find("#"))
    then
      vim.notify("Split/join skipped a possible comment or template")
      return {}
    end
  end
  return positions
end

return function(visual)
  if vim.b.big_file or not vim.bo.modifiable or vim.bo.buftype ~= "" then return end
  local splitjoin = require("mini.splitjoin")
  local region
  if visual then
    if vim.fn.visualmode() ~= "v" then
      return vim.notify("Select one bracket pair, including both brackets")
    end
    region = splitjoin.get_visual_region()
    local text = table.concat(
      vim.api.nvim_buf_get_text(
        0,
        region.from.line - 1,
        region.from.col - 1,
        region.to.line - 1,
        region.to.col,
        {}
      ),
      "\n"
    )
    if not (text:match("^%b()$") or text:match("^%b{}$") or text:match("^%b[]$")) then
      return vim.notify("Select one bracket pair, including both brackets")
    end
  end
  splitjoin.toggle({
    region = region,
    split = { hooks_pre = { safe } },
    join = { hooks_pre = { safe } },
  })
end
