-- Invoked by portable-smoke.py only after an attached, initialized editor
-- acknowledges a redraw. Keep project construction out of the timed sections.
local api, uv = vim.api, vim.uv
assert(
  vim.env.NVIM_BENCH_ROOT
    and uv.fs_realpath(vim.fn.stdpath("config")) == uv.fs_realpath(vim.env.NVIM_BENCH_ROOT),
  "use portable-smoke.py --bench"
)
assert(#api.nvim_list_uis() > 0 and vim.v.vim_did_enter == 1)
local results = {}
local function measure(label, callback)
  local started = uv.hrtime()
  callback()
  results[label] = (uv.hrtime() - started) / 1e6
end
local function resources(prefix)
  results[prefix .. "_plugins"] = require("lazy").stats().loaded
  results[prefix .. "_modules"] = vim.tbl_count(package.loaded)
  results[prefix .. "_autocmds"] = #api.nvim_get_autocmds({})
  results[prefix .. "_buffers"] = #api.nvim_list_bufs()
  results[prefix .. "_windows"] = #api.nvim_list_wins()
  results[prefix .. "_lua_kib"] = collectgarbage("count")
  local rss = uv.resident_set_memory()
  if rss then results[prefix .. "_rss_kib"] = rss / 1024 end
end
resources("startup")
-- Isolate an external process round trip from the editor operations that
-- follow. Project setup, Git commits and creation of files are not timed.
local function run_git(...)
  local result = vim.system({ "git", ... }):wait(5000)
  assert(result.code == 0 and result.signal == 0, result.stderr)
end
measure("git_process", function()
  run_git("--version")
end)
local root = vim.fn.tempname()
local function git(dir, ...)
  run_git("-C", dir, ...)
end
for _, directory in ipairs({ root, root .. "/other" }) do
  vim.fn.mkdir(directory, "p")
  git(directory, "init", "-q")
  for _, db in ipairs({ "debug.json", "release.json" }) do
    vim.fn.writefile({ "[]" }, directory .. "/" .. db)
  end
end
api.nvim_set_current_dir(root)
vim.fn.writefile({ "local function f()", "  return 1", "end" }, "source.lua")
git(root, "add", "source.lua")
git(
  root,
  "-c",
  "user.name=Fixture",
  "-c",
  "user.email=test@example.org",
  "commit",
  "--no-gpg-sign",
  "-qm",
  "base"
)
vim.fn.writefile({ "local function f()", "  return 2", "end" }, "source.lua")
vim.fn.writefile({ "def f():", "    return 1" }, "source.py")
vim.fn.writefile({ "int main() {", "  return 0;", "}" }, "source.cpp")
vim.fn.writefile(vim.fn["repeat"]({ "-- " .. string.rep("x", 117) }, 10000), "large.lua")
vim.fn.writefile({ "ordinary file" }, "ordinary.txt")
measure("first_file", function()
  vim.cmd.edit("ordinary.txt")
  vim.cmd("redraw!")
end)
assert(api.nvim_get_current_line() == "ordinary file")
for _, name in ipairs({ "source.lua", "source.py", "source.cpp", "large.lua" }) do
  measure(name, function()
    vim.cmd.edit(name)
    vim.cmd("redraw!")
  end)
  if name == "large.lua" then
    assert(vim.b.big_file, "large-file threshold")
    results.large_active_at_redraw = vim.treesitter.highlighter.active[api.nvim_get_current_buf()]
        and 1
      or 0
    measure("large_highlight_stop", function()
      assert(vim.wait(5000, function()
        return not vim.treesitter.highlighter.active[api.nvim_get_current_buf()]
      end, 5))
    end)
  else
    measure(name .. "_parser", function()
      local parser = vim.treesitter.get_parser(0, nil, { error = false })
      if parser then parser:parse() end
      results[name .. "_has_parser"] = parser and 1 or 0
      results[name .. "_highlighted"] = vim.treesitter.highlighter.active[api.nvim_get_current_buf()]
          and 1
        or 0
    end)
  end
end
vim.cmd("buffer source.lua")
measure("fold_ready", function()
  assert(
    vim.wait(3000, function()
      return vim.fn.foldlevel(2) > 0
    end, 5),
    "no Lua fold"
  )
end)
measure("fold_commands_20", function()
  for _ = 1, 20 do
    vim.cmd("normal! zMzR")
  end
end)
measure("buffer_pairs_20", function()
  for _ = 1, 20 do
    vim.cmd("buffer source.py | buffer source.lua")
  end
end)
local close = require("config.util").delete_buffer_keep_windows
local scratch = {}
for i = 1, 10 do
  scratch[i] = api.nvim_create_buf(true, false)
end
measure("buffer_close_10", function()
  for _, buf in ipairs(scratch) do
    assert(close(buf) == "deleted" and not api.nvim_buf_is_valid(buf))
  end
end)
measure("splits_10", function()
  for _ = 1, 10 do
    vim.cmd("vsplit | close")
  end
end)
vim.cmd("tab split")
measure("tab_pairs_10", function()
  for _ = 1, 10 do
    vim.cmd("tabprevious | tabnext")
  end
end)
vim.cmd("tabclose")
measure("statusline_100", function()
  for _ = 1, 100 do
    api.nvim_eval_statusline(vim.o.statusline, { maxwidth = 180 })
  end
end)
measure("redraw_20", function()
  for _ = 1, 20 do
    vim.cmd("redraw!")
  end
end)
local diagnostics = {}
for i = 1, 200 do
  diagnostics[i] = { lnum = 0, col = 0, message = "sample" .. i }
end
local ns = api.nvim_create_namespace("benchmark")
measure("diagnostics_tabline_20", function()
  vim.diagnostic.set(ns, 0, diagnostics)
  for _ = 1, 20 do
    api.nvim_eval_statusline(vim.o.tabline, { use_tabline = true })
  end
end)
vim.diagnostic.reset(ns)
local function discover()
  local entries = require("config.keymap_picker").help_lines()
  assert(#entries > 0)
  results.keymap_entries = #entries
end
measure("keymaps_first", discover)
measure("keymaps_repeat", discover)
measure("telescope_buffers", function()
  measure("telescope_construct", function()
    require("telescope.builtin").buffers({ previewer = false })
  end)
  local buf = api.nvim_get_current_buf()
  local picker = require("telescope.actions.state").get_current_picker(buf)
  local completed
  picker:register_completion_callback(function()
    completed = picker.manager
  end)
  measure("telescope_results_wait", function()
    assert(vim.wait(3000, function()
      return completed and completed == picker.manager and completed:num_results() > 1
    end, 5))
  end)
  local before, target = completed, vim.fn.bufnr("source.cpp")
  picker:set_prompt("source.cpp")
  assert(vim.wait(3000, function()
    -- Every result set passes through a count of one while filling.
    local selected = picker:get_selection()
    return completed ~= before
      and completed == picker.manager
      and completed:num_results() == 1
      and selected
      and selected.bufnr == target
  end, 5))
  require("telescope.actions").close(buf)
end)
results.native_sorter = package.loaded["fzf_lib"] and 1 or 0
local shell
measure("terminal_open", function()
  vim.cmd("37ToggleTerm")
  shell = assert(require("toggleterm.terminal").get(37))
end)
-- A PTY can echo input before its shell is ready. Wait for the child to
-- write a marker in the synthetic project, outside the open() interval.
measure("terminal_command_wait", function()
  shell:send("echo ready > shell-ready.txt")
  assert(
    vim.wait(10000, function()
      return vim.fn.filereadable("shell-ready.txt") == 1
        and vim.trim(vim.fn.readfile("shell-ready.txt")[1] or "") == "ready"
    end, 5),
    "terminal command did not run"
  )
end)
measure("terminal_toggle", function()
  shell:toggle()
  shell:toggle()
end)
measure("terminal_shutdown", function()
  local job = shell.job_id
  shell:shutdown()
  assert(vim.fn.jobwait({ job }, 5000)[1] ~= -1)
end)
-- The first file can load nvim-dap through breakpoint persistence. Time
-- the UI module separately from the FileType and BufEnter work in open().
do
  local editor, windows = api.nvim_get_current_win(), vim.fn.winnr("$")
  local heap = collectgarbage("count")
  measure("dap_ui", function()
    local ui
    measure("dap_ui_load", function()
      ui = require("dapui")
    end)
    measure("dap_ui_open", ui.open)
    assert(vim.fn.winnr("$") > windows, "DAP UI did not open any splits")
    measure("dap_ui_close", ui.close)
  end)
  results.dap_ui_lua_delta_kib = collectgarbage("count") - heap
  assert(vim.fn.winnr("$") == windows, "DAP UI left splits open")
  assert(api.nvim_get_current_win() == editor, "DAP UI changed editor focus")
end
measure("neo_tree", function()
  require("neo-tree.command").execute({ action = "show", source = "filesystem", position = "left" })
end)
local function tree_contains(name)
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    local buf = api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype == "neo-tree" then
      for _, line in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do
        if line:find(name, 1, true) then return true end
      end
    end
  end
  return false
end
measure("neo_tree_wait", function()
  assert(vim.wait(5000, function()
    return tree_contains("ordinary.txt")
  end, 5))
end)
vim.fn.writefile({ "new file" }, "refreshed.txt")
measure("neo_tree_refresh", function()
  require("neo-tree.sources.manager").refresh("filesystem")
end)
measure("neo_tree_refresh_wait", function()
  assert(vim.wait(5000, function()
    return tree_contains("refreshed.txt")
  end, 5))
end)
-- Wait for a real tree above before saving. The active sidebar closes
-- on save. A pending first render can otherwise masquerade as a restore.
local auto = require("auto-session")
vim.cmd("vsplit source.py")
measure("session_save", function()
  assert(auto.save_session(root))
end)
vim.cmd("only | edit ordinary.txt")
assert(#api.nvim_tabpage_list_wins(0) == 1)
measure("session_restore", function()
  assert(auto.restore_session(root))
end)
measure("session_layout_wait", function()
  assert(
    vim.wait(5000, function()
      local files = {}
      for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
        local buf = api.nvim_win_get_buf(win)
        files[vim.fs.basename(api.nvim_buf_get_name(buf))] =
          api.nvim_buf_get_lines(buf, 0, 1, false)[1]
      end
      return files["source.py"] == "def f():" and files["source.lua"] == "local function f()"
    end, 5),
    "session did not restore both files"
  )
end)
measure("scoper_projects", function()
  local scoper = require("scoper")
  for _, dir in ipairs({ root .. "/other", root }) do
    api.nvim_set_current_dir(dir)
    assert(uv.fs_realpath(scoper.status_snapshot().root) == uv.fs_realpath(dir))
    for _, file in ipairs({ "debug.json", "release.json" }) do
      scoper.select_database(file)
      local state = scoper.status_snapshot()
      assert(not state.unsaved and vim.fs.basename(state.database) == file)
    end
  end
end)
-- Select the same tracked change regardless of the restored split order.
vim.cmd("buffer source.lua")
local working = api.nvim_get_current_buf()
measure("git_review", function()
  vim.cmd("DiffviewOpen")
  assert(
    vim.wait(5000, function()
      local view = require("diffview.lib").get_current_view()
      -- Diffview sets initialized while both panes can still be null buffers.
      if
        not (
          view
          and view.initialized
          and view.cur_layout
          and view.panel.cur_file
          and view.panel.cur_file.path == "source.lua"
        )
      then
        return false
      end
      local index, worktree
      for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
        local buf = api.nvim_win_get_buf(win)
        local name = api.nvim_buf_get_name(buf):gsub("\\", "/")
        local line = api.nvim_buf_get_lines(buf, 1, 2, false)[1]
        if name:match("/:0:/source%.lua$") then index = line end
        if buf == working then worktree = line end
      end
      return index == "  return 1" and worktree == "  return 2"
    end, 10),
    "review did not display the staged and working versions of source.lua"
  )
  vim.cmd("DiffviewClose")
end)
assert(#vim.lsp.get_clients() == 0, "unexpected language server")
-- The LSP bridge calls refresh() on first FileType even when no tools
-- were requested. A fresh profile must never start a registry download.
assert(not require("mason.settings").current.registry_cache.refresh, "registry refresh enabled")
assert(
  vim.fn.isdirectory(vim.fn.stdpath("data") .. "/mason/registries") == 0,
  "registry downloaded"
)
resources("end")
return results
