-- Opt-in only: scripts/portable-smoke.py supplies a disposable config/state
-- and bounds this process externally. No test harness or language tools needed.
local phase = assert(arg[1], "use scripts/portable-smoke.py")
assert(phase == "prepare" or phase == "smoke" or phase == "stress", "unknown check phase")
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.go.loadplugins = true
local errors, notify = {}, vim.notify
-- luacheck: ignore 122
vim.notify = function(message, level, opts)
  if level == vim.log.levels.ERROR then errors[#errors + 1] = tostring(message) end
  return notify(message, level, opts)
end
vim.g.portable_smoke_prepare = phase == "prepare"
dofile("init.lua")
assert(package.loaded.lazy, "plugin bootstrap did not finish")
local lazy = require("lazy")
local config = require("lazy.core.config")
config.options.checker.enabled = false
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
if phase == "prepare" then
  -- Only this preparation phase may repair a dedicated disposable cache.
  -- Look up the original lock beside the fixture, outside Lazy's config copy.
  local check = dofile(repo .. "/tests/plugin_revisions.lua")
  local lock, root = repo .. "/lazy-lock.json", config.options.root
  local stale, missing = check(lock, root)
  if missing or #stale > 0 then
    lazy.restore({ wait = true, show = false })
    stale, missing = check(lock, root)
    assert(
      not missing and #stale == 0,
      "Restore did not match the source lock\n" .. table.concat(stale, "\n")
    )
  end
  assert(#errors == 0, table.concat(errors, "\n"))
  print("Locked plugins prepared; language-tool and native-sorter builds disabled")
  return
end

assert(
  require("config.settings").get("ui.reduced_motion") == true,
  "smoke UI requires reduced motion"
)
assert(#vim.api.nvim_list_uis() > 0, "smoke workflows require the runner UI")
-- A native crash can close the RPC channel before a Lua traceback arrives.
-- Send progress through the embedded UI channel. Windows can lose stderr
-- on a native exit, even after flushing the stream.
local function checkpoint(action)
  vim.rpcnotify(1, "portable_smoke_stage", action)
end
checkpoint("verify literal session names and review ownership")
do
  -- Run against the actual installed fork on every native smoke runner.
  -- Keep these sessions out of the shared plugin cache.
  local auto = require("auto-session")
  local settings = require("auto-session.config")
  local saved_root = auto.get_root_dir()
  local dir = vim.fn.tempname() .. "/"
  assert(vim.fn.mkdir(dir, "p") == 1)
  settings.root_dir = dir
  assert(auto.save_session("one two"))
  local active = vim.v.this_session
  local review = active .. ".diffview.json"
  assert(vim.fn.writefile({ "original" }, review) == 0)
  assert(not auto.delete_session("one%20two"))
  assert(not auto.restore_session("one/20two"))
  assert(active == vim.v.this_session and auto.manually_named_session)
  assert(auto.save_session("one%20two"))
  assert(auto.delete_session("one%20two"))
  assert(vim.fn.readfile(review)[1] == "original")
  assert(auto.delete_session("one two"))
  assert(not vim.uv.fs_lstat(review))
  settings.root_dir = saved_root
  assert(vim.fn.delete(dir, "rf") == 0)
end
checkpoint("start numbered background shell")
local cycles = phase == "stress" and tonumber(vim.env.NVIM_STRESS_CYCLES or "25") or 1
local terminal_cycles = cycles
local function terminal_jobs()
  local jobs = 0
  for _, channel in ipairs(vim.api.nvim_list_chans()) do
    if channel.mode == "terminal" and channel.stream == "job" and channel.exitcode == -1 then
      jobs = jobs + 1
    end
  end
  return jobs
end
do
  -- Exercise actual lazy dispatch before loading the UI stack. A range stub
  -- would reject this ID in a one-line buffer before the plugin ever loads.
  assert(not package.loaded.toggleterm, "Toggleterm loaded during startup")
  assert(vim.api.nvim_buf_line_count(0) == 1)
  local original = vim.api.nvim_get_current_win()
  -- A marker from the child distinguishes executed input from PTY echo.
  -- Use a relative path inside the disposable config, including on Windows.
  vim.cmd(
    [[37TermExec cmd="echo cold-start > cold.txt" open=0 name="background shell" direction=horizontal]]
  )
  local terminals = require("toggleterm.terminal")
  local shell = assert(terminals.get(37))
  local channel = shell.job_id
  assert(shell.display_name == "background shell" and not shell:is_open())
  assert(vim.api.nvim_get_current_win() == original)
  assert(
    vim.wait(10000, function()
      return vim.fn.filereadable("cold.txt") == 1
        and vim.trim(vim.fn.readfile("cold.txt")[1] or "") == "cold-start"
    end, 10),
    "the background command did not run in the project"
  )
  checkpoint("open external PTY and cycle terminal focus")
  -- Model a debugger or external runner with its own, unmanaged PTY.
  -- An external terminal must keep its channel and native mappings.
  local other = vim.api.nvim_create_buf(false, true)
  local external = vim.api.nvim_buf_call(other, function()
    return vim.fn.jobstart({
      vim.v.progpath,
      "--headless",
      "-u",
      "NONE",
      "-i",
      "NONE",
      "-c",
      "lua vim.wait(30000)",
      "-c",
      "qa!",
    }, { term = true })
  end)
  assert(external > 0 and not vim.b[other].toggle_number)
  assert(terminal_jobs() == 2, "missing managed or external PTY")
  for _, map in ipairs(vim.api.nvim_buf_get_keymap(other, "t")) do
    assert(map.lhs ~= "<C-H>", "Toggleterm took over an external terminal")
  end
  local function hooks()
    return #vim.api.nvim_get_autocmds({ group = "ToggleTermCommands" })
      + #vim.api.nvim_get_autocmds({ group = "ToggleTermBuffer" })
  end
  local registered = hooks()
  checkpoint("recover a duplicate shell after the original split becomes an editor")
  dofile(repo .. "/tests/fixtures/terminal_window.lua")(shell)
  for _ = 1, terminal_cycles do
    vim.cmd("37TermFocus")
    assert(shell:is_focused() and not vim.bo[shell.bufnr].buflisted)
    vim.cmd("37TermHide")
    assert(shell.job_id == channel and vim.api.nvim_get_current_win() == original)
  end
  assert(not vim.tbl_contains(require("scope").buffers(), shell.bufnr))
  require("config.session").save_scopes()
  assert(not assert(vim.g.ScopeState):find("term://", 1, true), "session included a terminal")
  assert(hooks() == registered, "focus and hide duplicated Toggleterm handlers")
  assert(vim.fn.jobwait({ channel }, 0)[1] == -1, "toggle replaced or terminated the shell")
  checkpoint("shut down managed shell")
  shell:shutdown()
  assert(vim.fn.jobwait({ channel }, 5000)[1] ~= -1, "shell survived shutdown")
  assert(not terminals.get(37) and not vim.api.nvim_buf_is_valid(shell.bufnr))
  assert(vim.fn.jobwait({ external }, 0)[1] == -1, "managed shutdown stopped an external job")
  checkpoint("stop external PTY")
  vim.fn.jobstop(external)
  assert(vim.fn.jobwait({ external }, 5000)[1] ~= -1)
  if vim.api.nvim_buf_is_valid(other) then vim.api.nvim_buf_delete(other, { force = true }) end
end

checkpoint("check C++ indentation across the line threshold")
dofile(repo .. "/tests/fixtures/cpp_indent.lua")
checkpoint("check empty inserts and the latest-change star")
dofile(repo .. "/tests/fixtures/scrollbar_insert.lua")(
  repo,
  "init.lua",
  phase == "stress" and 50 or 1
)
-- A separate process keeps the upstream namespace count out of the host samples.
do
  local probe = vim
    .system({
      vim.v.progpath,
      "--headless",
      "-u",
      "NONE",
      "-i",
      "NONE",
      "-l",
      repo .. "/tests/manual/gitsigns_namespaces.lua",
      config.plugins["gitsigns.nvim"].dir,
    }, { text = true })
    :wait(15000)
  assert(probe.code == 0 and probe.signal == 0, probe.stderr)
  checkpoint(vim.trim(probe.stderr .. probe.stdout))
end
checkpoint("check quickfix, panel and Visual mapping counts")
dofile(repo .. "/tests/fixtures/mapping_counts.lua")(repo, "init.lua")
checkpoint("jump to a reference in a modified file with an escaped URI")
dofile(repo .. "/tests/fixtures/trouble_references.lua")
checkpoint("compare Trouble quickfix and location list columns with native jumps")
dofile(repo .. "/tests/fixtures/trouble_columns.lua")
checkpoint("resolve a literal debugger source and preserve a modified URI target")
dofile(repo .. "/tests/fixtures/debug_source.lua")
checkpoint("choose a label in a second view of the same buffer")
dofile(repo .. "/tests/fixtures/window_labels.lua")
checkpoint("open the shipped keymap help")
vim.cmd.help("config-keymaps")
assert(vim.fn.expand("%:t") == "config-keymaps.txt", "wrong keymap help page")
vim.cmd.helpclose()
checkpoint("load editor integrations")
lazy.load({
  plugins = {
    "mason-lspconfig.nvim",
    "telescope.nvim",
    "neo-tree.nvim",
    "nvim-dap-ui",
    "conform.nvim",
    "gitsigns.nvim",
  },
})
checkpoint("search literal filenames with Neo-tree")
dofile(repo .. "/tests/fixtures/explorer_search.lua")
checkpoint("replace and clear the Neo-tree prompt")
dofile(repo .. "/tests/fixtures/explorer_prompt.lua")
local path = vim.fn.getcwd() .. "/sample % # [x].txt"
vim.fn.writefile({ "portable smoke", "second line" }, path)
vim.cmd.edit({ args = { path }, magic = { file = false } })
local source, source_win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
assert(vim.api.nvim_buf_get_lines(source, 0, 1, false)[1] == "portable smoke")
assert(vim.fn.exists(":WorkspaceInfo") == 2 and vim.fn.exists(":ScoperToggle") == 2)
assert(require("config.workspace").snapshot().launch_file, "workspace inspection failed")
if vim.fn.has("win32") == 1 then
  checkpoint("verify cmd.exe working directory")
  -- Drive the configured terminal through its normal mapping and read the
  -- child shell's own cwd from disk. This also exercises ConPTY input.
  local cwd = vim.fn.getcwd()
  local project = cwd .. "/project [x] & spaces"
  assert(vim.fn.mkdir(project) == 1)
  assert(vim.uv.chdir(project))
  vim.cmd.lcd(".")
  local shell = vim.o.shell
  vim.o.shell = "cmd.exe"
  vim.cmd.normal(vim.g.mapleader .. "th")
  local term = assert(require("toggleterm.terminal").get(1), "terminal mapping did not open cmd")
  term:send("cd > cwd.txt")
  local output = project .. "/cwd.txt"
  assert(
    vim.wait(5000, function()
      return vim.fn.filereadable(output) == 1
        and vim.fs.normalize(vim.fn.readfile(output)[1] or ""):lower()
          == vim.fs.normalize(project):lower()
    end),
    "cmd did not report the literal project directory"
  )
  term:send("exit")
  assert(
    vim.wait(5000, function()
      return not vim.api.nvim_buf_is_loaded(term.bufnr)
        and vim.api.nvim_get_current_win() == source_win
    end),
    "terminal exit did not return to the source window"
  )
  vim.o.shell = shell
  assert(vim.uv.chdir(cwd))
  vim.cmd.lcd(".")
end
checkpoint("reorder and close a shared file without crossing tab boundaries")
do
  local api = vim.api
  local left = api.nvim_get_current_tabpage()
  vim.cmd.edit("shared.txt")
  local shared = api.nvim_get_current_buf()
  local function before(a, b)
    local positions = {}
    for index, item in ipairs(require("bufferline").get_elements({ refresh = true }).elements) do
      positions[item.id] = index
    end
    return assert(positions[a]) < assert(positions[b])
  end
  vim.cmd.normal("[B")
  assert(before(shared, source))
  vim.cmd.tabedit("other.txt")
  local other, right = api.nvim_get_current_buf(), api.nvim_get_current_win()
  api.nvim_set_current_buf(shared)
  vim.cmd.normal("]B")
  assert(before(other, shared))
  api.nvim_set_current_tabpage(left)
  assert(before(shared, source) and api.nvim_get_current_buf() == shared)
  vim.cmd.normal(vim.g.mapleader .. "bd")
  assert(api.nvim_get_current_win() == source_win and api.nvim_get_current_buf() == source)
  assert(not api.nvim_buf_is_valid(shared) and api.nvim_win_get_buf(right) == other)
  assert(vim.bo[source].buflisted and not vim.bo[other].buflisted)
  api.nvim_set_current_win(right)
  assert(vim.bo[other].buflisted and not vim.bo[source].buflisted)
  vim.cmd.tabclose()
  if api.nvim_buf_is_valid(other) then api.nvim_buf_delete(other, {}) end
end
checkpoint("exercise sessions, pickers and debugger UI")
local session = require("config.session")
session.save_scopes()
assert(session.restore_scopes(), "real scope.nvim session bridge failed")

-- A single open file would still be selected if Telescope ignored the
-- query. Wait for both candidates, then for a new, filtered result set.
local other_file = vim.api.nvim_create_buf(true, false)
vim.api.nvim_buf_set_name(other_file, vim.fn.getcwd() .. "/unrelated.txt")
require("telescope.builtin").buffers({ previewer = false })
local prompt = vim.api.nvim_get_current_buf()
local picker = require("telescope.actions.state").get_current_picker(prompt)
local function contains(buf)
  if not picker.manager then return false end
  for i = 1, picker.manager:num_results() do
    if picker.manager:get_entry(i).bufnr == buf then return true end
  end
  return false
end
assert(
  vim.wait(2000, function()
    return contains(source) and contains(other_file)
  end, 10),
  "buffer picker omitted a listed buffer"
)
local initial = picker.manager
picker:set_prompt("sample")
assert(
  vim.wait(2000, function()
    return picker.manager ~= initial and contains(source) and not contains(other_file)
  end, 10),
  "buffer picker did not filter the query"
)
require("telescope.actions").close(prompt)
assert(
  vim.wait(1500, function()
    return vim.api.nvim_get_current_win() == source_win and vim.api.nvim_get_current_buf() == source
  end, 10),
  "canceling the picker did not restore the editor"
)
vim.api.nvim_buf_delete(other_file, { force = true })

local explorer = require("neo-tree.command")
explorer.execute({
  action = "show",
  source = "filesystem",
  position = "left",
  dir = vim.fn.getcwd(),
})
explorer.execute({ action = "show", source = "buffers", position = "left" })
explorer.execute({ action = "show", source = "filesystem", position = "left" })
local side
for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
  if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "neo-tree" then side = win end
end
assert(side and vim.wo[side].winfixwidth, "explorer fixed-width sidebar missing")
-- Select from a real Neo-tree window. The host must focus the editor
-- without replacing the explorer or touching a different tab.
local sidebar_buf = vim.api.nvim_win_get_buf(side)
vim.api.nvim_set_current_win(side)
local select = vim.ui.select
vim.ui.select = function(items, _, choose)
  for _, item in ipairs(items) do
    if item.id == source then return choose(item) end
  end
  error("sample missing from the live buffer list")
end
local selected, selection_error = pcall(require("bufferline").select)
vim.ui.select = select
assert(selected, tostring(selection_error))
assert(vim.api.nvim_get_current_win() == source_win, "selection did not restore editor focus")
assert(vim.api.nvim_win_get_buf(side) == sidebar_buf, "selection replaced Neo-tree")
local width = vim.api.nvim_win_get_width(side)
local ui, summaries = require("dapui"), require("bufferline.diagnostics")
-- Passing only diagnostics = "nvim_lsp" selects the fork's uncached scan.
-- Read the live host options so these cycles exercise the shipped cache.
local options = require("bufferline.config").get().options
assert(options.diagnostics == "nvim_lsp" and options.diagnostics_cache, "diagnostic cache disabled")
local namespace = vim.api.nvim_create_namespace("portable-smoke")
vim.diagnostic.config({ virtual_text = false, signs = false, underline = false })
local function drain()
  local finished = false
  vim.defer_fn(function()
    finished = true
  end, 50)
  assert(
    vim.wait(1000, function()
      return finished
    end, 10),
    "event queue did not drain"
  )
end
local function control_buffer()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    -- The disposable config uses DAP UI's default controls.element = "repl".
    if vim.bo[buf].filetype == "dap-repl" then
      assert(vim.wo[win].winbar:find("v:lua._dapui.play", 1, true), "DAP toolbar disappeared")
      return buf
    end
  end
  error("DAP control window missing")
end
local function cycle()
  local buffer = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(buffer, vim.fn.getcwd() .. "/cycle.txt")
  vim.api.nvim_buf_set_lines(buffer, 0, -1, false, { "cycle" })
  local diagnostics = {}
  for index = 1, 200 do
    diagnostics[index] = { lnum = 0, col = 0, message = "check " .. index, severity = 2 }
  end
  vim.diagnostic.set(namespace, buffer, diagnostics)
  assert(summaries.get(options)[buffer].count == 200)
  for _ = 1, 20 do
    assert(summaries.get(options)[buffer].count == 200)
  end
  ui.open()
  drain()
  control_buffer()
  -- DAP opens outside the existing explorer. A temporary left split can
  -- donate its width to DAP on close, even with winfixwidth enabled.
  local layouts = require("dapui.windows").layouts
  local sidebar, console = layouts[1].opened_wins[1], layouts[2].opened_wins[2]
  local console_width = vim.api.nvim_win_get_width(console)
  vim.cmd("topleft 12vsplit")
  vim.cmd.close()
  assert(
    vim.wait(1000, function()
      return vim.api.nvim_win_get_width(sidebar) == 40
        and vim.api.nvim_win_get_width(console) == console_width
        and vim.api.nvim_win_get_width(side) == width
    end, 10),
    "DAP or explorer dimensions drifted"
  )
  ui.close()
  drain()
  assert(vim.api.nvim_win_get_width(side) == width, "sidebar width drift")
  session.save_scopes()
  assert(session.restore_scopes())
  assert(summaries.get(options)[buffer].count == 200, "scope restore lost diagnostics")
  vim.api.nvim_buf_delete(buffer, { force = true })
  assert(summaries.get(options)[buffer].count == 0, "stale diagnostic count")
end
-- Warm lazy resources before comparing lifecycle counts, including async UI work.
cycle()
drain()
cycle()
drain()
-- A wiped control buffer must regain its toolbar without accumulating handlers.
-- Exercise the plugin's actual buffer factories.
ui.open()
drain()
local old_control = control_buffer()
vim.api.nvim_buf_delete(old_control, { force = true })
ui.open()
local replacement = control_buffer()
assert(replacement ~= old_control, "DAP control buffer was not recreated")
drain()
assert(control_buffer() == replacement, "Deferred callback displaced the new toolbar")
ui.close()
drain()
-- Compare equivalent warmed layouts. Keep a second boundary after panel
-- cleanup and idle delivery to distinguish one-shot callbacks from leaks.
local function resources()
  collectgarbage("collect")
  local snapshot = {
    lua_kib = math.floor(collectgarbage("count")),
    buffers = #vim.api.nvim_list_bufs(),
    loaded_buffers = 0,
    windows = #vim.api.nvim_list_wins(),
    tabs = #vim.api.nvim_list_tabpages(),
    timers = 0,
    active_timers = 0,
    processes = 0,
    terminal_jobs = terminal_jobs(),
    lsp_clients = #vim.lsp.get_clients(),
    plugins = lazy.stats().loaded,
    groups = {},
    ungrouped = vim.empty_dict(),
    diagnostic_buffers = vim.empty_dict(),
  }
  local rss = vim.uv.resident_set_memory()
  if rss then snapshot.rss_kib = math.floor(rss / 1024) end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then
      snapshot.loaded_buffers = snapshot.loaded_buffers + 1
    end
  end
  -- luv exposes its own handles. Neovim's native jobs are counted via
  -- channel metadata instead. Don't call jobwait() inside a snapshot.
  vim.uv.walk(function(handle)
    if handle:is_closing() then return end
    local kind = handle:get_type()
    if kind == "timer" then
      snapshot.timers = snapshot.timers + 1
      if handle:is_active() then snapshot.active_timers = snapshot.active_timers + 1 end
    elseif kind == "process" then
      snapshot.processes = snapshot.processes + 1
    end
  end)
  local hooks = vim.api.nvim_get_autocmds({})
  snapshot.autocmds = #hooks
  for _, item in ipairs(hooks) do
    local name = item.group_name or "ungrouped"
    snapshot.groups[name] = (snapshot.groups[name] or 0) + 1
    if name == "nvim.diagnostic.buf_wipeout" then
      -- Neovim 0.13 creates this on the first diagnostic access per
      -- buffer. A new valid owner is different from a duplicate handler.
      local buf = item.buf
      assert(buf and vim.api.nvim_buf_is_valid(buf), "orphaned diagnostic handler")
      local id = tostring(buf)
      assert(not snapshot.diagnostic_buffers[id], "duplicate diagnostic handler for #" .. id)
      snapshot.diagnostic_buffers[id] = vim.bo[buf].filetype
    elseif not item.group then
      -- Include the event and site without publishing temporary paths or
      -- arbitrary command text in a retained artifact.
      local info = type(item.callback) == "function" and debug.getinfo(item.callback, "S")
      local file = info and info.source:match("([^/\\]+%.lua)$")
      local site = file and file .. ":" .. info.linedefined or (info and "Lua" or "command")
      local key = item.event .. " " .. site
      snapshot.ungrouped[key] = (snapshot.ungrouped[key] or 0) + 1
    end
  end
  snapshot.control_handlers = snapshot.groups.DAPUIControls or 0
  return snapshot
end

local before = resources()
assert(before.control_handlers > 0, "DAP control lifecycle was not exercised")
local samples, checkpoints = { before = before }, {}
local function sample(label)
  local snapshot = resources()
  samples[label] = snapshot
  local delta = vim.empty_dict()
  for site, count in pairs(snapshot.ungrouped) do
    local extra = count - (before.ungrouped[site] or 0)
    if extra > 0 then delta[site] = extra end
  end
  checkpoints[label] = delta
  return snapshot
end

local started = vim.uv.hrtime()
for index = 1, cycles do
  assert(
    (vim.uv.hrtime() - started) / 1e9 < math.max(15, cycles * 0.6),
    "lifecycle cycle budget exceeded"
  )
  cycle()
  if index == 1 or index == 5 or index % 25 == 0 then sample(tostring(index)) end
end
drain()
local after = sample("after")
assert(after.control_handlers == before.control_handlers, "DAP control handlers accumulated")
assert(
  after.buffers <= before.buffers and after.loaded_buffers <= before.loaded_buffers,
  "buffers accumulated"
)
assert(after.windows == before.windows and after.tabs == before.tabs, "windows or tabs accumulated")
assert(after.terminal_jobs == 0 and after.lsp_clients == 0, "unexpected terminal or LSP client")
local growth = {}
for group, count in pairs(after.groups) do
  if count > (before.groups[group] or 0) then
    growth[#growth + 1] = group .. ": " .. (before.groups[group] or 0) .. " -> " .. count
    assert(not group:match("^user_"), "config autocommands accumulated: " .. group)
  end
end
table.sort(growth)
explorer.execute({ action = "close" })
ui.close()
drain()
local closed = sample("after_close")
-- The blocking RPC prevents natural idle delivery. Measure both sides of
-- this event with the same layout, including grouped matchparen callbacks.
vim.api.nvim_exec_autocmds("SafeState", {})
local idle = sample("after_safe_state")
assert(#errors == 0, table.concat(errors, "\n"))
return {
  terminal_cycles = terminal_cycles,
  matchparen_before_safe_state = closed.groups.matchparen or 0,
  matchparen_after_safe_state = idle.groups.matchparen or 0,
  ungrouped_growth = checkpoints,
  phase = phase,
  cycles = cycles,
  seconds = (vim.uv.hrtime() - started) / 1e9,
  before = before,
  after = after,
  samples = samples,
  observed_autocmd_growth = growth,
}
