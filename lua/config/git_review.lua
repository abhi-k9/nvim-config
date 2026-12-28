-- lua/plugins/git.lua routes Git review mappings here. Each Diffview tab
-- remembers its checkout and return window. Only one revision lookup can
-- be pending across all tabs.
local util = require("config.util")
local M = {}
local api = vim.api
local pending

local function origin(win)
  return { win = win, buf = api.nvim_win_get_buf(win) }
end

-- Use window and tab handles because users can reorder tabs. Storing the
-- origin on each review tab also lets nested reviews close in reverse order.
function M.opened(view)
  pending = nil
  local tab = api.nvim_list_tabpages()[vim.fn.tabpagenr("#")]
  local adapter = view.adapter
  local root = adapter and adapter.config_key == "git" and adapter.ctx.toplevel or nil
  vim.t[view.tabpage].git_review = {
    origin = tab and tab ~= view.tabpage and origin(api.nvim_tabpage_get_win(tab)) or nil,
    root = root,
  }
  -- A panel has no filesystem path. Give new Git tabs their own cwd so
  -- history, worktrees and newly launched terminals follow the review.
  if root and view.tabpage == api.nvim_get_current_tabpage() and root ~= vim.fn.getcwd() then
    api.nvim_cmd({ cmd = "tcd", args = { root }, magic = { file = false, bar = false } }, {})
  end
end

function M.close()
  pending = nil
  local review = vim.t.git_review
  if not review then return end
  local tab, from = api.nvim_get_current_tabpage(), review.origin
  -- Let the plugin veto closing modified index buffers. Never force-close
  -- or replace a buffer in a window the user has since repurposed.
  if
    not require("diffview").close(nil, { force = false })
    or api.nvim_tabpage_is_valid(tab)
    or not from
  then
    return
  end
  if api.nvim_win_is_valid(from.win) and api.nvim_win_get_buf(from.win) == from.buf then
    api.nvim_set_current_win(from.win)
  end
end

local function open(args, root)
  local tab = api.nvim_get_current_tabpage()
  local from = origin(api.nvim_get_current_win())
  -- A resolved checkout goes through literal_cpath. Passing it as -C would
  -- expand names such as "tree [ab]" again, including on session restore.
  require("diffview").open(args, root)
  -- An identical comparison can reuse an existing tab without view_opened.
  local review = vim.t.git_review
  if review and tab ~= api.nvim_get_current_tabpage() then
    review.origin = from
    vim.t.git_review = review
  end
end

local function warn(text)
  vim.notify(text, vim.log.levels.WARN, { title = "Git review" })
end

-- Track Diffview's whole-file choices by callback. A user mapping can
-- reuse the same keys, and the one-pane layout disables the 'diff' option.
local sides = { "<leader>cso", "<leader>cst", "<leader>csb" }
local side_callbacks = {}
function M.register_sides(mappings, overrides)
  for _, map in ipairs(mappings) do
    if map[1] == "n" and vim.list_contains(sides, map[2]) then
      local lhs = vim.keycode(map[2])
      side_callbacks[map[3]] = lhs
      -- Diffview restores local mappings by their literal key sequence.
      -- Expand <leader> for that lookup and keep the chord visible in help.
      local opts = vim.tbl_extend("force", map[4], { desc = map[4].desc .. " (" .. map[2] .. ")" })
      table.insert(overrides, { "n", map[2], false })
      table.insert(overrides, { "n", lhs, map[3], opts })
    end
  end
end

function M.is_side(map)
  -- maparg reports a local flag, nvim_buf_get_keymap reports the buffer id.
  local lhs = side_callbacks[map.callback]
  return lhs ~= nil and map.buffer ~= 0 and map.mode == "n" and map.lhsraw == lhs
end

local function side(lhs)
  local map = vim.fn.maparg(lhs, "n", false, true)
  if M.is_side(map) then return map end
end

function M.side_prefix()
  if not vim.t.git_review then return false end
  for _, lhs in ipairs(sides) do
    if side(lhs) then return true end
  end
  return false
end

-- A choice made from OURS, THEIRS or BASE still replaces LOCAL. Follow
-- the pinned conflict_choose_side action to its actual target pane.
local function merge_result()
  local view = require("diffview.lib").get_current_view()
  local layout = view and view.cur_layout
  local main = layout and layout:get_main_win()
  local buf = main and main.file and main.file.bufnr
  if buf and main:is_valid() and api.nvim_win_get_buf(main.id) == buf then return buf end
end

-- which-key normally replays the full chord. After a tab switch, replaying
-- <leader>cso in ordinary editing could swap a parameter and insert a line.
-- Give each popup callbacks tied to the original buffer and its current text.
function M.side_choices()
  local choices = {}
  if not vim.t.git_review then return choices end
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local result = merge_result()
  if not result then return choices end
  local tick = api.nvim_buf_get_changedtick(buf)
  local name, result_tick = api.nvim_buf_get_name(result), api.nvim_buf_get_changedtick(result)
  for _, lhs in ipairs(sides) do
    local map = side(lhs)
    if map then
      local function choose()
        if api.nvim_get_current_win() ~= win or api.nvim_get_current_buf() ~= buf then return end
        if not vim.t.git_review or api.nvim_buf_get_changedtick(buf) ~= tick then return end
        if
          merge_result() ~= result
          or api.nvim_buf_get_name(result) ~= name
          or api.nvim_buf_get_changedtick(result) ~= result_tick
        then
          return
        end
        local current = side(lhs)
        if current and current.callback == map.callback then map.callback() end
      end
      choices[#choices + 1] = { lhs:sub(-1), choose, desc = map.desc, buf = buf }
    end
  end
  return choices
end

function M.show_sides()
  local ok, wk = pcall(require, "which-key")
  if ok and type(wk) == "table" and type(wk.show) == "function" then
    wk.show({ keys = "<leader>cs", mode = "n" })
    return
  end
  -- Without the popup a late o must not become Normal-mode open-line.
  local choices = M.side_choices()
  api.nvim_echo({ { "Replace entire file?  o OURS   t THEIRS   b BASE   Esc cancel" } }, false, {})
  local read, key = pcall(vim.fn.getcharstr)
  api.nvim_echo({}, false, {})
  if read then
    for _, choice in ipairs(choices) do
      if choice[1] == key then return choice[2]() end
    end
  end
end

-- expand() follows 'shellslash' on Windows. Compare its result in the
-- same form as Git and Diffview, preserving literal backslashes on POSIX.
local function git_separators(path)
  if vim.fn.has("win32") == 1 then path = path:gsub("\\", "/") end
  return path
end

local function current_file()
  local name = api.nvim_buf_get_name(0)
  if util.is_file_buffer(0) and not name:match("^%a[%w+.-]+://") then
    return git_separators(name)
  end
end

-- literal_cpath protects the Git lookup, but :tcd still expands $NAME
-- and braced variables even with magic.file=false. Check names directly.
-- Calling expand() on a worktree name could evaluate backticks.
local function expands_variable(path)
  if not path:find("$", 1, true) then return false end
  for name in path:gmatch("%$([%w_]+)") do
    if os.getenv(name) ~= nil then return true end
  end
  for name in path:gmatch("%${([^}]+)}") do
    if os.getenv(name) ~= nil then return true end
  end
  return false
end

local function safe_source(path)
  path = path or current_file() or git_separators(vim.fn.getcwd())
  -- Diffview normalizes separators even on POSIX, so a literal "a\b"
  -- can open the separate checkout "a/b".
  local reason
  if path:find("[\r\n]") or (vim.fn.has("win32") == 0 and path:find("\\", 1, true)) then
    reason = "Diffview cannot preserve this filename literally: "
  elseif expands_variable(path) then
    reason = "Git review may expand an environment variable in "
  end
  if reason then
    warn(reason .. path .. ". Use Git directly in the intended checkout.")
    return false
  end
  return true
end

-- The public refresh hook includes hidden bare repositories. Keep the
-- displayed paths in row order so activation checks the current environment,
-- even if a variable changed since the last refresh.
function M.worktrees(view, entries)
  if not api.nvim_tabpage_is_valid(view.tabpage) then return end
  local include_bare = require("diffview.config").get_config().worktree_overview.include_bare
  local paths = {}
  for _, entry in ipairs(entries) do
    if include_bare or not entry.is_bare then paths[#paths + 1] = entry.path end
  end
  vim.t[view.tabpage].git_review_rows = paths
end

function M.enter_worktree()
  -- Check before opening. The entered hook cannot cancel the action.
  local paths = vim.t.git_review_rows
  if not paths or #paths ~= vim.fn.line("$") then
    return warn("Worktree list unavailable. Refresh with R before choosing a worktree.")
  end
  if safe_source(paths[vim.fn.line(".")]) then
    require("diffview.actions").worktree_overview_enter()
  end
end

function M.toggle()
  pending = nil
  if vim.t.git_review then return M.close() end
  if safe_source() then open({}) end
end

function M.repo_history()
  pending = nil
  if safe_source() then api.nvim_cmd({ cmd = "DiffviewFileHistory", args = {} }, {}) end
end

function M.overview()
  pending = nil
  -- Diffview checks its own git_cmd, which may be an absolute path.
  if safe_source() then vim.cmd.DiffviewWorktreeOverview() end
end

-- Diffview reads the buffer name literally for line history, but still
-- expands explicit -C and file arguments. Escape those for Neovim and
-- use Git's literal pathspec so [ab] never selects a sibling.
local function literal(path)
  if path:find("[\r\n\\]") then return end
  local escaped = vim.fn.fnameescape(path)
  local expanded = vim.fn.expand(escaped, false, true)
  if #expanded == 1 and git_separators(expanded[1]) == path then return escaped end
end

-- Walk literal parent names (including $NAME). A .git file identifies
-- linked worktrees and submodules. Ignore empty placeholder directories.
local function checkout(file)
  for dir in vim.fs.parents(file or vim.fs.joinpath(vim.fn.getcwd(), ".")) do
    local marker = vim.fs.joinpath(dir, ".git")
    local stat = vim.uv.fs_stat(marker)
    if stat and (stat.type == "file" or vim.uv.fs_stat(marker .. "/HEAD")) then return dir end
  end
end

local function git_path(root, path)
  local prefix = root:gsub("/$", "") .. "/"
  if vim.startswith(path, prefix) then return literal(":(literal)" .. path:sub(#prefix + 1)) end
end

local function unsafe_path()
  warn(
    "Current-file Diffview history cannot preserve this filename literally. "
      .. "Use repository history (<leader>gH) to select the file explicitly."
  )
end

function M.history(pin_local, selection)
  pending = nil
  local path = current_file()
  if not path then return warn("Current-file history requires an ordinary named file buffer") end
  if not safe_source(path) then return end
  local args = pin_local and { "--pin-local" } or {}
  local range
  local special = path:find("[%*%?%[]") or path:find("/:", 1, true)
  if special then
    -- The :(literal) prefix is specific to Git. For a selected range,
    -- Diffview passes the filename directly to git log -L.
    local root = checkout(path)
    local dir = root and literal(root)
    local spec = root and git_path(root, path)
    if not dir or not spec then return unsafe_path() end
    table.insert(args, "-C=" .. dir)
    if not selection then table.insert(args, spec) end
  elseif not selection then
    table.insert(args, "%")
  end
  if selection then
    local first, last = vim.fn.line("v"), vim.fn.line(".")
    range = { math.min(first, last), math.max(first, last) }
    vim.cmd.normal({ "\27", bang = true })
  end
  if special then
    require("diffview").file_history(range, args)
  else
    api.nvim_cmd({ cmd = "DiffviewFileHistory", args = args, range = range }, {})
  end
end

-- Prefer the view's own worktree even from a virtual panel with a different
-- editor cwd. Otherwise use the nearest checkout (including .git files).
local function context(file)
  if vim.fn.executable("git") == 0 then return warn("Git is not on PATH") end
  local review = vim.t.git_review
  local root
  if review then
    root = review.root
  else
    local source = file or current_file()
    if not safe_source(source) then return end
    root = checkout(source)
  end
  if not root then return warn("Open a file or directory in a Git worktree") end
  root = git_separators(root)
  if safe_source(root) then return root end
end

function M.staged()
  pending = nil
  local root = context()
  if root then open({ "--adapter=git", "--cached" }, root) end
end

-- Ask Git to resolve the revision as a single argument. Pass only the
-- verified commit ID to Diffview so input cannot become a flag or range.
function M.compare(file_only)
  pending = nil
  local file = file_only and current_file() or nil
  if file_only and not file then return warn("Choose an ordinary named file to compare") end
  local root = context(file)
  if not root then return end
  local path = file and git_path(root, file)
  if file and not path then return warn("Diffview cannot represent this file path literally") end

  -- Both the prompt and Git finish asynchronously. Recheck the source
  -- after each one so a late reply cannot open a review in another window.
  local request = origin(api.nvim_get_current_win())
  local cwd, name = vim.fn.getcwd(), api.nvim_buf_get_name(0)
  local tick = file_only and api.nvim_buf_get_changedtick(0)
  pending = request
  local function current()
    return pending == request
      and api.nvim_get_current_win() == request.win
      and api.nvim_get_current_buf() == request.buf
      and api.nvim_buf_get_name(0) == name
      and (not file_only or api.nvim_buf_get_changedtick(0) == tick)
      and vim.fn.getcwd() == cwd
  end

  local prompt = file_only and "Compare file with revision: "
    or "Review HEAD against merge base of: "
  vim.ui.input({ prompt = prompt, default = file_only and "HEAD" or nil }, function(rev)
    if not current() or request.started then return end
    request.started = true
    rev = vim.trim(rev or "")
    if rev == "" then
      pending = nil
      return
    end
    if rev:match("^%-") or rev:find("%c") or rev:find("..", 1, true) then
      pending = nil
      return warn("Enter one Git revision, without options or ranges")
    end

    local cmd = { "git", "--no-optional-locks", "-C", root }
    vim.list_extend(
      cmd,
      file_only and { "rev-parse", "--verify", "--end-of-options", rev .. "^{commit}" }
        or { "merge-base", "--", "HEAD", rev }
    )
    local ok, err = pcall(
      vim.system,
      cmd,
      { text = true, timeout = 10000 },
      vim.schedule_wrap(function(result)
        if not current() then return end
        pending = nil
        local sha = vim.trim(result.stdout or "")
        if result.code == 124 then return warn("Git timed out resolving the revision") end
        if not util.process_ok(result) or not sha:match("^%x+$") then
          return warn(
            file_only and "Git could not resolve that commit"
              or "No merge base found. Check HEAD and the chosen revision."
          )
        end
        local args = { "--adapter=git" }
        if file_only then
          vim.list_extend(args, { sha, "--", path })
        else
          table.insert(args, sha .. "..HEAD")
        end
        open(args, root)
      end)
    )
    if not ok then
      pending = nil
      warn("Could not start Git: " .. tostring(err))
    end
  end)
end

return M
