-- Shared by Telescope's listed buffers and Scope's all-tabs picker. Work on
-- buffer IDs, never on the displayed (possibly shortened) paths.
local api = vim.api
local util = require("config.util")
local M = {}

local questions = {
  close = "Close this buffer in all tabs?",
  save = "Save changes to disk?",
  save_close = "Save and close in all tabs?",
  reload = "Discard unsaved edits and reload from disk in all tabs?",
}

local function ineligible(buf, action)
  if not api.nvim_buf_is_valid(buf) then return "gone" end
  local bo = vim.bo[buf]
  if action == "close" then return bo.modified and "unsaved changes" or nil end
  if not util.is_file_buffer(buf) or not api.nvim_buf_is_loaded(buf) then
    return "needs a loaded, named file"
  end
  if bo.readonly or not bo.modifiable then return "read-only" end
  if not bo.modified then
    if action == "save_close" then return end -- Only close this row.
    return "unchanged"
  end
  local path = api.nvim_buf_get_name(buf)
  local stat, _, code = vim.uv.fs_stat(path)
  -- A new file may be created only if it was already missing at approval.
  if action ~= "reload" and code == "ENOENT" then return nil, false end
  if not stat or stat.type ~= "file" then return "no regular file" end
  if action == "reload" and vim.fn.filereadable(path) == 0 then return "no readable file" end
  return nil, stat
end

-- Collect approvals before touching anything. Cancel (including Esc) backs
-- out of the whole batch, even after Yes on an earlier row.
local function approve(targets, action)
  local approved, all = {}, false
  local question = questions[action]
  for _, target in ipairs(targets) do
    if action == "close" and vim.bo[target.buf].buftype == "terminal" then
      question = question .. " Closing a terminal stops its job."
      break
    end
  end
  for i, target in ipairs(targets) do
    local answer = 1
    if not all then
      local msg = question .. "\n" .. target.label
      if #targets == 1 then
        if vim.fn.confirm(msg, "&Yes\n&Cancel", 2) ~= 1 then return end
      else
        msg = msg .. ("\n%d of %d eligible marks (including hidden marks)"):format(i, #targets)
        answer = vim.fn.confirm(msg, "&Yes\n&Skip\n&All remaining\n&Cancel", 4)
        if answer ~= 1 and answer ~= 2 and answer ~= 3 then return end
        all = answer == 3
      end
    end
    if answer ~= 2 then approved[#approved + 1] = target end
  end
  return approved
end

local function write(buf)
  -- A hidden buffer's modified flag can be cleared when :write returns,
  -- even if a BufWritePost hook made another edit. Observe the flag at
  -- the end of that event, after formatting and the actual write.
  local edited = false
  local watch = api.nvim_create_autocmd("BufWritePost", {
    buf = buf,
    callback = function()
      edited = vim.bo[buf].modified
    end,
  })
  local ok, err = pcall(api.nvim_buf_call, buf, function()
    vim.cmd("silent write")
  end)
  pcall(api.nvim_del_autocmd, watch)
  -- An earlier post-write hook can edit the buffer and then throw before
  -- our observer runs. All writes here started dirty. On failure keep the
  -- buffer protected even if Neovim reset the flag while unwinding.
  if (edited or not ok) and api.nvim_buf_is_loaded(buf) then vim.bo[buf].modified = true end
  return ok, err
end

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

local function output_options(buf)
  local bo, options = vim.bo[buf], {}
  for _, key in ipairs(write_options) do
    options[key] = bo[key]
  end
  return options
end

local function restore_draft(buf, draft, options)
  local bo = vim.bo[buf]
  -- A failed read can make the buffer read-only. Keep those protections
  -- even if restoring the draft encounters another error.
  local readonly, modifiable = bo.readonly, bo.modifiable
  -- Internal toggles must not run user OptionSet hooks on the empty buffer.
  vim.cmd("noautocmd setlocal noreadonly modifiable")
  local ok, err = pcall(function()
    api.nvim_buf_set_lines(buf, 0, -1, false, draft)
    for _, key in ipairs(write_options) do
      if bo[key] ~= options[key] then bo[key] = options[key] end
    end
    bo.modified = true
  end)
  if readonly then vim.cmd("noautocmd setlocal readonly") end
  if not modifiable then vim.cmd("noautocmd setlocal nomodifiable") end
  if not ok then error(err) end
end

local function reload(buf, options)
  -- :edit! clears the text before BufReadPre can veto the read. Snapshot
  -- just the current approved buffer, never the entire marked batch.
  local draft = api.nvim_buf_get_lines(buf, 0, -1, false)
  local bo = vim.bo[buf]
  local listed, tab = bo.buflisted, api.nvim_get_current_tabpage()
  -- Neovim can reset 'modified' after BufReadPost, even on success.
  -- The native read doesn't advance changedtick between these events.
  local read_tick, edited
  local watch = api.nvim_create_autocmd({ "BufReadPre", "BufReadPost" }, {
    buf = buf,
    callback = function(ev)
      if ev.event == "BufReadPre" then
        read_tick = api.nvim_buf_get_changedtick(buf)
      else
        edited = bo.modified
      end
    end,
  })
  local ok, err = pcall(api.nvim_buf_call, buf, function()
    -- The lines API represents both an empty buffer and a blank line as
    -- { "" }. Only the former should write zero bytes.
    if #draft == 1 and draft[1] == "" and vim.fn.wordcount().bytes == 0 then draft[1] = nil end
    vim.cmd("silent keepalt keepjumps edit!")
  end)
  pcall(api.nvim_del_autocmd, watch)
  if api.nvim_buf_is_loaded(buf) then
    -- :edit! also lists hidden files owned by other Scope tabs.
    if not listed and api.nvim_get_current_tabpage() == tab then bo.buflisted = false end
    if edited or (not ok and read_tick and api.nvim_buf_get_changedtick(buf) ~= read_tick) then
      bo.modified = true
    elseif not ok and not bo.modified then
      api.nvim_buf_call(buf, function()
        restore_draft(buf, draft, options)
      end)
    end
  end
  return ok, err
end

local function unchanged(target)
  local buf = target.buf
  return api.nvim_buf_is_valid(buf)
    and api.nvim_buf_get_name(buf) == target.name
    and api.nvim_buf_get_changedtick(buf) == target.tick
    -- Changing the BOM or file format doesn't advance changedtick.
    and (not target.options or vim.deep_equal(target.options, output_options(buf)))
end

local function perform(target, action)
  local buf = target.buf
  -- A previous save/read hook can rename, edit or remove a later target.
  -- "All" authorizes only the versions the user was asked about.
  local reason, version = ineligible(buf, action)
  if reason then return reason end
  if not unchanged(target) then return "changed since confirmation" end
  -- The same buffer and name can point at a different file after confirm().
  if target.version ~= version and not util.same_file_version(target.version, version) then
    return "file changed since confirmation"
  end
  if action == "close" or not vim.bo[buf].modified then return end
  local ok, err
  if action == "reload" then
    ok, err = reload(buf, target.options)
  else
    ok, err = write(buf)
  end
  if not ok then return tostring(err):match("^[^\n]+") end
  if
    not api.nvim_buf_is_valid(buf)
    or api.nvim_buf_get_name(buf) ~= target.name
    or vim.bo[buf].modified
  then
    return "buffer changed during operation"
  end
end

local function collect(entries, action)
  local targets, skipped = {}, {}
  for _, entry in ipairs(entries) do
    local buf = entry.bufnr
    if buf and api.nvim_buf_is_valid(buf) then
      local name = api.nvim_buf_get_name(buf)
      local label = name ~= "" and vim.fn.strtrans(name) or ("[No Name] #%d"):format(buf)
      local reason, version = ineligible(buf, action)
      if reason then
        skipped[#skipped + 1] = label .. " (" .. reason .. ")"
      else
        targets[#targets + 1] = {
          buf = buf,
          name = name,
          label = label,
          tick = api.nvim_buf_get_changedtick(buf),
          version = version,
          options = action ~= "close" and output_options(buf) or nil,
        }
      end
    end
  end

  return targets, skipped
end

local function apply(prompt, picker, action)
  local entries = picker:get_multi_selection()
  if #entries == 0 then entries = { picker:get_selection() } end
  local targets, skipped = collect(entries, action)
  local approved = approve(targets, action)
  if not approved then return end
  local pending = {}
  for _, target in ipairs(approved) do
    if not api.nvim_buf_is_valid(prompt) then break end
    local reason = perform(target, action)
    if reason then
      skipped[#skipped + 1] = target.label .. " (" .. reason .. ")"
    elseif action == "close" or action == "save_close" then
      -- A successful write can include formatting. Remember the saved version.
      target.tick = api.nvim_buf_get_changedtick(target.buf)
      if target.options then target.options = output_options(target.buf) end
      pending[#pending + 1] = target
    end
  end

  -- Later write hooks can also change an earlier, already saved target.
  local close = {}
  for _, target in ipairs(pending) do
    if unchanged(target) then
      close[#close + 1] = target.buf
    else
      skipped[#skipped + 1] = target.label .. " (changed since confirmation)"
    end
  end
  if #close > 0 and api.nvim_buf_is_valid(prompt) then util.delete_buffers_from_picker(close) end
  if #skipped > 0 then
    vim.notify(
      ("Skipped %d: %s"):format(#skipped, table.concat(vim.list_slice(skipped, 1, 3), ", ")),
      vim.log.levels.WARN
    )
  end
  -- Write and delete hooks may have closed the picker. Both pickers cache
  -- the read-only and modified flags in the last two indicator columns.
  if #approved == 0 or not api.nvim_buf_is_valid(prompt) then return end
  local changed = action == "reload" and {} or nil
  for _, entry in ipairs(entries) do
    if entry.indicator and api.nvim_buf_is_valid(entry.bufnr) then
      local bo = vim.bo[entry.bufnr]
      local flags = (bo.readonly and "=" or " ") .. (bo.modified and "+" or " ")
      if entry.indicator:sub(-2) ~= flags then
        entry.indicator = entry.indicator:sub(1, -3) .. flags
        if changed then changed[entry] = true end
      end
    end
  end
  if changed then
    -- A full refresh resets the highlighted row asynchronously. Reload
    -- never removes entries, so redraw just the visible changed rows.
    if not next(changed) or not picker.manager then return end
    local index = 0
    for entry in picker.manager:iter() do
      index = index + 1
      if index > picker.max_results then break end
      if changed[entry] then picker:entry_adder(index, entry) end
    end
  elseif #close > 0 then
    picker:delete_selection(function(entry)
      return not api.nvim_buf_is_valid(entry.bufnr)
    end)
  else
    picker:refresh()
  end
end

function M.action(action)
  return function(prompt)
    -- confirm() can move an Insert-mode cursor off the end of a query.
    -- Keep the next character (and Ctrl-u) working at the original position.
    local cursor = api.nvim_win_get_cursor(0)
    apply(prompt, require("telescope.actions.state").get_current_picker(prompt), action)
    if api.nvim_get_current_buf() == prompt then api.nvim_win_set_cursor(0, cursor) end
  end
end

return M
