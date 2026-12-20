-- The persistence and handoff specs launch separate editors. Loading Diffview in the writer must
-- not hide a missing lazy trigger in the reader.
local barrier = dofile("tests/fixtures/barrier.lua")
local repo, phase = unpack(arg)
vim.go.loadplugins = true
dofile("tests/minimal_init.lua")
vim.api.nvim_set_current_dir(repo)
local session = require("auto-session")
local config = require("auto-session.config")
config.root_dir, config.auto_save = repo .. "/.git/sessions/", false
local path = config.root_dir .. "Review.vim"
assert(not package.loaded["diffview.lib"])

local function review_ready()
  local lib = package.loaded["diffview.lib"]
  local view = lib and lib.get_current_view()
  if not view or not vim.t.git_review then return false end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.api.nvim_buf_get_name(buf):match("/:0:/a.txt$") then
      return vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "base"
    end
  end
  return false
end

local function pause()
  barrier.publish(".git/ready", "ready")
  assert(vim.wait(20000, function()
    return vim.fn.filereadable(".git/go") == 1
  end))
end

local function shutdown()
  vim.env.AUTOSESSION_UNIT_TESTING, vim.env.NVIM = "1", nil
  config.auto_save, config.suppressed_dirs = true, {}
  vim.v.this_session, session.manually_named_session = path, true
  local writer = require("auto-session.atomic")
  local save = writer.save
  writer.save = function(...)
    vim.fn.writefile({ "writer" }, ".git/exit-writers", "a")
    return save(...)
  end
  vim.cmd("qall!")
end

if phase == "redirect" then
  -- Register before Diffview loads. A native write redirects v:this_session
  -- while the managed script still matches its published version on disk.
  local other = repo .. "/.git/other.vim"
  vim.api.nvim_create_autocmd("SessionWritePost", {
    once = true,
    callback = function()
      vim.cmd("noautocmd mksession! " .. vim.fn.fnameescape(other))
    end,
  })
  vim.cmd.edit("b.txt")
  vim.cmd.DiffviewOpen()
  assert(vim.wait(4000, review_ready))
  local results = {}
  table.insert(config.save_complete_cmds, function(result)
    results[#results + 1] = result
  end)
  local saved = session.save_session("Review")
  assert(vim.fn.getfsize(path) > 0 and vim.v.this_session == other)
  assert(not vim.uv.fs_stat(path .. ".diffview.json"))
  assert(not vim.uv.fs_stat(other .. ".diffview.json"))
  assert(saved == false and #results == 1, vim.inspect(results))
  assert(results[1].published and not results[1].success and results[1].reason == "error")
  return
end

if phase == "review-error" or phase == "native" then
  vim.cmd.edit("b.txt")
  vim.cmd.DiffviewOpen()
  assert(vim.wait(4000, review_ready))
  if phase == "native" then
    vim.cmd("mksession! .git/native.vim")
    assert(vim.fn.getfsize(".git/native.vim.diffview.json") > 0)
    assert(not vim.uv.fs_stat(path))
    vim.cmd.DiffviewClose()
    vim.cmd("qall!")
  end

  local review = path .. ".diffview.json"
  local rename, attempts = vim.uv.fs_rename, 0
  local results = {}
  table.insert(config.save_complete_cmds, function(result)
    results[#results + 1] = result
  end)
  local function fail_rename(from, to)
    if to == review then
      attempts = attempts + 1
      return nil, "injected review rename failure"
    end
    return rename(from, to)
  end
  for attempt = 1, 2 do
    local before = vim.uv.fs_lstat(review) and vim.fn.readfile(review, "b")
    vim.uv.fs_rename = fail_rename -- luacheck: ignore 122
    assert(session.save_session("Review") == false, "reported success after a failed review rename")
    vim.uv.fs_rename = rename -- luacheck: ignore 122
    assert(attempts == attempt and vim.fn.filereadable(path) == 1)
    assert(#results == 2 * attempt - 1)
    local result = results[#results]
    assert(not result.success and result.published and result.reason == "error")
    assert(result.error:find("Diffview", 1, true))
    if before then
      assert(vim.deep_equal(before, vim.fn.readfile(review, "b")))
    else
      assert(not vim.uv.fs_lstat(review))
    end
    assert(session.save_session("Review") and vim.fn.getfsize(review) > 0)
    assert(#results == 2 * attempt and results[#results].success)
  end
  return
end

if phase == "delete" or phase == "delete-file" then
  local function delete_session()
    if phase == "delete-file" then return session.delete_session_file(path) end
    return session.delete_session("Review")
  end
  config.save_extra_cmds = {
    function()
      return "let g:Extra = 42"
    end,
  }
  config.save_and_restore_shada = true
  vim.fn.setreg("a", "review register")
  vim.cmd.edit("b.txt")
  vim.cmd.DiffviewOpen()
  assert(vim.wait(4000, review_ready))
  assert(session.save_session("Review"))
  local review = path .. ".diffview.json"
  local before, pre, post, removed = {}, 0, 0, false
  for _, file in ipairs({ path, config.root_dir .. "Reviewx.vim", path .. ".shada", review }) do
    assert(vim.fn.getfsize(file) > 0, file)
    before[file] = vim.fn.readfile(file, "b")
  end
  config.auto_save = true
  config.pre_delete_cmds = {
    function()
      pre = pre + 1
    end,
  }
  config.post_delete_cmds = {
    function()
      post = post + 1
      removed = not vim.uv.fs_lstat(review)
    end,
  }
  local delete, attempts = vim.fn.delete, 0
  vim.fn.delete = function(file, ...) -- luacheck: ignore 122
    if file == path then
      attempts = attempts + 1
      if attempts == 1 then return -1 end
    end
    return delete(file, ...)
  end
  assert(delete_session() == false)
  assert(pre == 1 and post == 0 and attempts == 1)
  assert(vim.v.this_session == path and session.manually_named_session and config.auto_save)
  for file, bytes in pairs(before) do
    assert(vim.deep_equal(bytes, vim.fn.readfile(file, "b")), file)
  end
  assert(delete_session() == true)
  assert(pre == 2 and post == 1 and attempts == 2 and removed)
  assert(vim.v.this_session == "" and not config.auto_save)
  for file in pairs(before) do
    assert(not vim.uv.fs_lstat(file), file)
  end
elseif phase == "hold-ordinary" or phase == "hold-publishing-review" then
  vim.cmd.edit("b.txt")
  -- Pause after publication and before the plugin sees SessionWritePost.
  vim.api.nvim_create_autocmd("SessionWritePost", { once = true, callback = pause })
  if phase == "hold-publishing-review" then
    vim.cmd.DiffviewOpen()
    assert(vim.wait(4000, review_ready), "review never opened")
  else
    require("lazy").load({ plugins = { "diffview-plus.nvim" } })
  end
  assert(session.save_session("Review") == false, "stale writer reported success")
  vim.cmd("qall!")
elseif phase == "remove" then
  assert(session.delete_session("Review"))
elseif phase == "autosave" or phase == "autosave-hidden" or phase == "shutdown" then
  vim.cmd.edit("b.txt")
  vim.cmd.DiffviewOpen()
  assert(vim.wait(4000, review_ready), "review never opened")
  if phase == "autosave-hidden" then
    vim.cmd.DiffviewToggleFiles()
    assert(
      vim.wait(2000, function()
        return not require("diffview.lib").get_current_view().panel:is_open()
      end),
      "panel did not close"
    )
  end
  if phase == "shutdown" then return shutdown() end
  -- Exercise the backend's automatic cleanup before our save hook runs.
  vim.env.AUTOSESSION_UNIT_TESTING = "1"
  config.auto_save, config.suppressed_dirs = true, {}
  vim.v.this_session, session.manually_named_session = path, true
  assert(session.auto_save_session(), "autosave did not publish")
  config.auto_save = false
  assert(vim.fn.filereadable(path .. ".diffview.json") == 1)
elseif phase == "save" or phase == "save-shared" or phase == "hold-review" then
  -- A pre-existing LOCAL is shared by the editor and the review.
  vim.cmd.edit(phase == "save-shared" and "a.txt" or "b.txt")
  vim.cmd.DiffviewOpen()
  assert(vim.wait(4000, review_ready), "review never opened")
  assert(session.save_session("Review"))
  assert(vim.fn.filereadable(vim.v.this_session .. ".diffview.json") == 1)
  if phase == "hold-review" then
    -- Diffview snapshots the script at ExitPre. A replacement after that
    -- snapshot looks like a local exit-time save to its VimLeave fallback.
    vim.api.nvim_create_autocmd("VimLeavePre", { once = true, callback = pause })
    vim.cmd("qall!")
  end
elseif phase == "ordinary" or phase == "reuse" or phase == "shutdown-ordinary" then
  if phase == "reuse" then
    assert(session.delete_session("Review"))
    assert(not vim.uv.fs_stat(path .. ".diffview.json"), "delete left stale review")
  end
  vim.cmd.edit("b.txt")
  if phase == "shutdown-ordinary" then return shutdown() end
  assert(session.save_session("Review"))
  assert(not package.loaded["diffview.session"], "ordinary save loaded Diffview")
elseif phase == "read-ordinary" or phase == "read-replaced" then
  require("lazy").load({ plugins = { "diffview-plus.nvim" } })
  assert(package.loaded["diffview.session"])
  assert(session.restore_session("Review"))
  -- Diffview cleans up after SessionLoadPost, then restores on the next tick.
  local done = false
  vim.schedule(function()
    vim.schedule(function()
      done = true
    end)
  end)
  assert(vim.wait(4000, function()
    return done
  end))
  assert(#vim.api.nvim_list_tabpages() == 1, "reopened stale review")
  assert(vim.fn.expand("%:t") == "b.txt")
  if phase == "read-ordinary" then
    assert(not vim.uv.fs_stat(path .. ".diffview.json"), "stale review file")
  end
else
  assert(session.restore_session("Review"))
  assert(vim.wait(4000, review_ready), "inert review after restore")
  assert(#vim.api.nvim_list_tabpages() == 2, "orphaned review tab")
  require("config.git_review").close()
  local source = phase == "restore-shared" and "a.txt" or "b.txt"
  assert(vim.fn.expand("%:t") == source, "lost the source file")
  if phase == "fail" then
    vim.api.nvim_create_autocmd("SessionWritePre", {
      once = true,
      callback = function()
        assert(vim.fn.setfperm(path, "r--r--r--") == 1)
      end,
    })
    local result = session.save_session("Review")
    assert(vim.fn.setfperm(path, "rw-------") == 1)
    assert(result == false)
    vim.cmd("qall!")
  end
end
