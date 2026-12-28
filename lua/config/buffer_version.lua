-- A destructive action or delayed window restore applies only to the
-- buffer the user saw. Changing the output format need not advance changedtick.
local api = vim.api
local M = {}

-- These options affect bytes on disk independently of the lines. Restore
-- binary first since changing it also adjusts other buffer-local options.
local write_options = {
  "binary",
  "fileencoding",
  "fileformat",
  "bomb",
  "endofline",
  "endoffile",
  "fixendofline",
}

function M.capture(buf)
  local bo, options = vim.bo[buf], {}
  for _, key in ipairs(write_options) do
    options[key] = bo[key]
  end
  return {
    buf = buf,
    name = api.nvim_buf_get_name(buf),
    tick = api.nvim_buf_get_changedtick(buf),
    options = options,
  }
end

function M.unchanged(snapshot)
  return api.nvim_buf_is_valid(snapshot.buf) and vim.deep_equal(snapshot, M.capture(snapshot.buf))
end

function M.restore_options(snapshot)
  local bo = vim.bo[snapshot.buf]
  for _, key in ipairs(write_options) do
    if bo[key] ~= snapshot.options[key] then bo[key] = snapshot.options[key] end
  end
end

return M
