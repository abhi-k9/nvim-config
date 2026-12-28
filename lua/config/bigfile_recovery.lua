-- Large files keep all their display and LSP restrictions when swap is enabled.
-- Resolve the policy at read time, not in a later callback in another project.
local M = {}
local api = vim.api
local watches = {}
local enabling

-- Match the threshold used for each read, including numeric Vim strings.
function M.size_limit()
  return tonumber(vim.g.big_file_size) or 1024 * 1024
end

local function policy()
  local value = require("config.settings").get("big_file.recovery", "never")
  if value == "never" or value == "on_edit" or value == "always" then return value end
  vim.notify_once(
    "big_file.recovery must be never, on_edit or always. Using never.",
    vim.log.levels.WARN
  )
  return "never"
end

function M.filename(buf)
  local path = api.nvim_buf_get_name(buf)
  if vim.bo[buf].buftype == "" and path ~= "" and not path:match("^%a[%w+.-]*://") then
    return path
  end
end

local function warn(buf, reason)
  vim.notify(
    ("%s: %s. Use :BigFileSwap to enable or retry recovery, or :write {new path} to save a copy."):format(
      api.nvim_buf_get_name(buf),
      reason
    ),
    vim.log.levels.WARN
  )
end

local function protected(buf)
  local name = vim.fn.swapname(buf)
  if name == "" then return false end
  -- :preserve can succeed on a displaced open descriptor while the
  -- reported pathname belongs to a different writer.
  local stat = vim.uv.fs_lstat(name)
  if not stat or stat.type ~= "file" then return false end
  return require("config.swap").owns_swap(vim.fn.swapinfo(name), api.nvim_buf_get_name(buf))
end

-- A late 'swapfile' change can bypass SwapExists. Check even unreadable
-- replacements at the path Neovim used before the read, then look for
-- matching headers elsewhere (including after :file or a directory change).
local function collision(buf, path)
  local name = vim.fn.swapname(buf)
  if name ~= "" and vim.uv.fs_lstat(name) then return true end
  local b = vim.b[buf]
  for _, record in pairs({ initial = b.big_file_swap, unreadable = b.swap_unreadable }) do
    if record.file == path and vim.uv.fs_lstat(record.path) then return true end
  end
  return #require("config.swap").swaps_for(path) > 0
end

local function enable(buf, manual)
  local path = M.filename(buf)
  if not path or not vim.b[buf].big_file then
    if manual then vim.notify(":BigFileSwap requires a local large file", vim.log.levels.WARN) end
    return
  end
  if vim.o.updatecount == 0 then
    return warn(buf, "Swap disabled by 'updatecount' (check :set updatecount?)")
  end

  -- Never recover over a draft or remove another editor's swap.
  local active = protected(buf)
  if not active and collision(buf, path) then
    if vim.g.swap_guard ~= false then vim.bo[buf].readonly = true end
    return warn(buf, "Another swap exists. Check its owner and recover any draft separately")
  end

  -- Keep the first checkpoint outside textlock. :preserve writes the swap
  -- now rather than waiting for 'updatetime' or another batch of edits.
  enabling = buf
  local ok, err = pcall(api.nvim_buf_call, buf, function()
    -- E303 can leave the option on without an actual file. Reapplying it
    -- lets a manual retry use the repaired directory without a risky reload.
    if not active then vim.bo.swapfile = true end
    vim.cmd("silent preserve")
  end)
  enabling = nil
  if not ok or not protected(buf) then
    return warn(
      buf,
      "Swap checkpoint failed. Check free space and :set directory? "
        .. tostring(err or ""):match("[^\n]*")
    )
  end
  if manual then
    vim.b[buf].big_file_recovery = "on"
    vim.notify("Recovery swap: " .. vim.fn.swapname(buf))
  end
end

local function first_edit(buf)
  if not M.filename(buf) or protected(buf) then return end
  local mode = vim.b[buf].big_file_recovery
  if mode == "on_edit" then
    enable(buf, false)
  elseif vim.bo[buf].swapfile then
    warn(buf, "No swap for these edits. Check :set directory? updatecount?")
  else
    warn(buf, "Editing a large file without swap recovery")
  end
end

-- A hidden buffer can be edited through the API without a TextChanged
-- event. Observe actual line changes, then retire the observer once the
-- scheduled check has seen a dirty buffer. A write or undo can win the race.
local function changed(_, buf)
  local watch = watches[buf]
  if not watch or watch.done then
    watches[buf] = nil
    return true
  end
  if watch.pending then return end
  watch.pending = true
  vim.schedule(function()
    if watches[buf] ~= watch or watch.done or not api.nvim_buf_is_loaded(buf) then return end
    watch.pending = false
    if not vim.bo[buf].modified then return end
    watch.done = true
    first_edit(buf)
  end)
end

function M.watch(buf)
  -- :checktime can reload without detaching. Replace the pending check,
  -- but never install two listeners on the same buffer.
  if not watches[buf] then
    api.nvim_buf_attach(buf, false, {
      on_lines = changed,
      -- Without on_reload, Neovim detaches even a freshly registered
      -- listener after :checktime finishes BufReadPost. The read hooks
      -- already handle the replacement contents.
      on_reload = function() end,
      on_detach = function()
        watches[buf] = nil
      end,
    })
  end
  watches[buf] = {}
  if vim.bo[buf].modified then changed(nil, buf) end
end

function M.before_read(buf, large)
  local b, bo = vim.b[buf], vim.bo[buf]
  if watches[buf] then watches[buf].done = true end
  -- Explicit local settings win, including :noswapfile edit and a later
  -- :setlocal noswapfile while the option is already off.
  local previous = b.big_file_recovery
  if not large then
    if previous and previous ~= "off" and not bo.swapfile then bo.swapfile = true end
    b.big_file_swap = nil
    b.big_file_recovery = nil
    return
  end
  if previous == "off" or previous == "on" then return end
  if previous == nil and not bo.swapfile then
    b.big_file_recovery = "off"
    return
  end
  b.big_file_recovery = policy()
  local want = b.big_file_recovery == "always"
  if bo.modified or bo.swapfile == want then return end
  if not want then
    local name = vim.fn.swapname(buf)
    if name ~= "" then b.big_file_swap = { file = api.nvim_buf_get_name(buf), path = name } end
  end
  bo.swapfile = want
end

function M.setup()
  api.nvim_create_autocmd("OptionSet", {
    group = require("config.util").augroup("big_file_swap"),
    pattern = "swapfile",
    callback = function()
      if
        enabling ~= api.nvim_get_current_buf()
        and vim.b.big_file
        and vim.v.option_type ~= "global"
      then
        vim.b.big_file_recovery = vim.bo.swapfile and "on" or "off"
      end
    end,
  })
  api.nvim_create_user_command("BigFileSwap", function()
    enable(api.nvim_get_current_buf(), true)
  end, { desc = "Enable and checkpoint swap for the current large file" })
end

return M
