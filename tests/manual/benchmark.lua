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
local root = vim.fn.tempname()
local function git(dir, ...)
  local job = vim.system({ "git", "-C", dir, ... }):wait(5000)
  assert(job.code == 0, job.stderr)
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
git(root, "-c", "user.name=Fixture", "-c", "user.email=test@example.org", "commit", "-qm", "base")
vim.fn.writefile({ "local function f()", "  return 2", "end" }, "source.lua")
vim.fn.writefile({ "def f():", "    return 1" }, "source.py")
vim.fn.writefile({ "int main() {", "  return 0;", "}" }, "source.cpp")
vim.fn.writefile(vim.fn["repeat"]({ "-- " .. string.rep("x", 117) }, 10000), "large.lua")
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
measure("telescope_buffers", function()
  require("telescope.builtin").buffers({ previewer = false })
  local buf = api.nvim_get_current_buf()
  local picker = require("telescope.actions.state").get_current_picker(buf)
  assert(vim.wait(3000, function()
    return picker.manager and picker.manager:num_results() > 1
  end, 5))
  local before = picker.manager
  picker:set_prompt("source.cpp")
  assert(vim.wait(3000, function()
    return picker.manager ~= before and picker.manager:num_results() == 1
  end, 5))
  require("telescope.actions").close(buf)
end)
local shell
measure("terminal_open", function()
  vim.cmd("37ToggleTerm")
  shell = assert(require("toggleterm.terminal").get(37))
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
measure("dap_ui", function()
  local ui = require("dapui")
  ui.open()
  ui.close()
end)
measure("neo_tree", function()
  require("neo-tree.command").execute({ action = "show", source = "filesystem", position = "left" })
end)
local auto = require("auto-session")
measure("session_save", function()
  assert(auto.save_session(root))
end)
require("neo-tree.command").execute({ action = "close" })
measure("session_restore", function()
  assert(auto.restore_session(root))
  assert(
    vim.wait(3000, function()
      for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
        if vim.bo[api.nvim_win_get_buf(win)].filetype == "neo-tree" then return true end
      end
    end, 5),
    "explorer not restored"
  )
end)
require("neo-tree.command").execute({ action = "close" })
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
measure("git_review", function()
  vim.cmd("DiffviewOpen")
  assert(
    vim.wait(5000, function()
      local view = require("diffview.lib").get_current_view()
      return view and view.initialized and view.cur_layout ~= nil
    end, 10),
    "review did not open"
  )
  vim.cmd("DiffviewClose")
end)
assert(#vim.lsp.get_clients() == 0, "unexpected language server")
resources("end")
return results
