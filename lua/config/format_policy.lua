-- The write hook and inspection share the same boundaries. An explicit
-- <leader>cf or <leader>lf request does not go through these save gates.
local M = {}
local settings = require("config.settings")

function M.has_node()
  -- A copied npm launcher can remain executable after Node is removed.
  return vim.fn.executable("node") == 1
end

-- Even with --stdin-filename, Tombi looks for settings from its working
-- directory. A new buffer can still have a nonexistent parent.
function M.tombi_cwd(_, ctx)
  if vim.fn.isdirectory(ctx.dirname) == 1 then return ctx.dirname end
end

function M.editorconfig(dir)
  return vim.fs.find(".editorconfig", { path = dir, upward = true })[1]
end

function M.custom_save(opts)
  if opts.format_on_save ~= nil then return "format_on_save" end
  if opts.format_after_save ~= nil then return "format_after_save" end
end

function M.paused(buf)
  if vim.g.disable_autoformat then return "global" end
  if vim.b[buf].disable_autoformat then return "buffer" end
end

function M.exclusion(buf)
  local bo = vim.bo[buf]
  if not require("config.util").is_tooling_buffer(buf) then
    if vim.b[buf].big_file then return "large file" end
    return bo.buftype ~= "" and "special buffer" or "virtual file"
  end
  if bo.readonly then return "read-only" end
  if bo.binary then return "binary" end
  if bo.filetype == "diff" then return "diff filetype" end
  if not bo.modifiable then return "not modifiable" end
end

-- Standalone whitespace cleanup also runs when formatting is off. Only
-- the actual write may ask a user's predicate for permission to edit.
function M.trim_skip(buf, inspect)
  if vim.bo[buf].binary or vim.bo[buf].filetype == "diff" then
    return "excluded filetype or binary"
  end
  if vim.b[buf].big_file then return "large file" end
  local policy = settings.get("editing.trim_whitespace", true)
  if type(policy) == "function" then
    if inspect then return "callback at write time" end
    -- Only an explicit true authorizes edits. Bad project callbacks
    -- should neither strip whitespace nor prevent the write itself.
    local ok, result = pcall(policy, buf)
    if not ok or type(result) ~= "boolean" then
      local reason = ok and "expected a boolean" or tostring(result)
      vim.notify_once(
        "editing.trim_whitespace: " .. reason .. ". Skipping trim.",
        vim.log.levels.WARN
      )
      return "invalid callback"
    end
    if not result then return "callback declined" end
  elseif type(policy) ~= "boolean" then
    if inspect then return "invalid setting" end
    vim.notify_once(
      "editing.trim_whitespace must be a boolean or function. Skipping trim.",
      vim.log.levels.WARN
    )
    return "invalid setting"
  elseif not policy then
    return "disabled"
  end
  if
    vim.tbl_contains(
      settings.string_list("editing.trim_skip_filetypes", { "markdown", "diff" }),
      vim.bo[buf].filetype
    )
  then
    return "excluded filetype"
  end
  local ec = vim.b[buf].editorconfig
  if type(ec) == "table" and ec.trim_trailing_whitespace ~= nil then
    return "EditorConfig owns trim_trailing_whitespace"
  end
  -- Writing a panel to a path must never edit the panel itself.
  if not vim.bo[buf].modifiable or vim.bo[buf].readonly or vim.bo[buf].buftype ~= "" then
    return "protected or special buffer"
  end
end

return M
