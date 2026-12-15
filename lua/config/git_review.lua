-- Loaded on demand. Use Diffview's public entry points and lifecycle hooks.
local M = {}
local api = vim.api
local pending

local function origin(win)
  return { win = win, buf = api.nvim_win_get_buf(win) }
end

-- Tab-local state dies with its view, including on :tabclose. Keep handles,
-- not tab numbers (tabs move) or a global "last window" (reviews can nest).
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

local function open(args)
  local tab = api.nvim_get_current_tabpage()
  local from = origin(api.nvim_get_current_win())
  require("diffview").open(args)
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

-- Keep Diffview's complete Normal mappings. Match their callbacks, not a
-- coincidentally named user mapping or 'diff' (off in the one-pane layout).
local sides = { "<leader>cso", "<leader>cst", "<leader>csb" }
local side_callbacks = {}
function M.register_sides(mappings, overrides)
  for _, map in ipairs(mappings) do
    if map[1] == "n" and vim.list_contains(sides, map[2]) then
      local lhs = vim.keycode(map[2])
      side_callbacks[map[3]] = lhs
      -- Diffview restores pre-existing local maps by their literal API lhs.
      -- Spell the leader the same way and retain the chord in native help.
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

-- which-key normally replays the full chord. A tab switch during getchar
-- could replay it in ordinary editing, swapping a parameter and inserting
-- a line. Dynamic choices belong to one popup and never install mappings.
function M.side_choices()
  local choices = {}
  if not vim.t.git_review then return choices end
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local tick = api.nvim_buf_get_changedtick(buf)
  for _, lhs in ipairs(sides) do
    local map = side(lhs)
    if map then
      local function choose()
        if api.nvim_get_current_win() ~= win or api.nvim_get_current_buf() ~= buf then return end
        if not vim.t.git_review or api.nvim_buf_get_changedtick(buf) ~= tick then return end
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

-- The adapter normalizes separators even on POSIX. A literal backslash
-- there cannot be recovered by quoting the -C argument.
local function unsupported(path)
  return path:find("[\r\n]") or (vim.fn.has("win32") == 0 and path:find("\\", 1, true))
end

-- Overview selection now passes a literal root, but ordinary review actions
-- still expand paths. Keep the configured row policy consistent across actions.
-- Never probe an untrusted name with expand(), especially one with backticks.
local function ambiguous(path)
  return path:find("[%*%?%[$`{]") or unsupported(path)
end

-- See :help diffview-worktree-overview-hooks. The column is advisory:
-- activation must be guarded even while providers are still running.
local registered
function M.overview_opened()
  local overview = require("diffview.scene.views.worktree_overview.worktree_overview_view")
  if registered == overview then return end
  overview.register_status_provider(function(entry, done)
    done(not entry.is_bare and ambiguous(entry.path) and "BLOCKED" or nil)
  end)
  registered = overview
end

-- Even a path obtained from the current buffer can be re-expanded by
-- Diffview's path library when a whole component is an environment name.
-- This second expansion happens after command-line escaping.
local function env_component(path)
  if not path:find("$", 1, true) then return false end
  for part in path:gmatch("[^/]+") do
    local name = part:match("^%$(%S+)$")
    if name and os.getenv(name) ~= nil then return true end
  end
  return false
end

local function path_warning(path)
  if unsupported(path) then
    return warn(
      "Diffview cannot preserve this filename literally: "
        .. path
        .. ". Use Git directly in the intended checkout."
    )
  end
  if env_component(path) then
    return warn(
      "Diffview may expand an environment variable in "
        .. path
        .. ". Use Git directly in the intended checkout."
    )
  end
  warn(
    "Worktree path may expand: "
      .. path
      .. ". For a working tree diff, open a file there and use <leader>gd."
  )
end

function M.worktrees(view, entries)
  -- The refresh hook supplies rows in display order, including hidden bare
  -- repositories. Keep only ambiguous rows, scoped to this overview tab.
  if not api.nvim_tabpage_is_valid(view.tabpage) then return end
  local include_bare = require("diffview.config").get_config().worktree_overview.include_bare
  local rows = { count = 0 }
  local first
  for _, entry in ipairs(entries) do
    if include_bare or not entry.is_bare then
      rows.count = rows.count + 1
      if not entry.is_bare and ambiguous(entry.path) then
        rows[tostring(rows.count)] = entry.path
        first = first or entry.path
      end
    end
  end
  vim.t[view.tabpage].git_review_rows = rows
  if first and view.tabpage == api.nvim_get_current_tabpage() then path_warning(first) end
end

function M.enter_worktree()
  -- worktree_overview_entered is a notification, too late to veto dispatch.
  -- Intercept the public action instead. Fail closed during initial loading.
  local rows = vim.t.git_review_rows
  if not rows or rows.count ~= vim.fn.line("$") then
    return warn("Worktree list unavailable. Refresh with R before choosing a worktree.")
  end
  local path = rows[tostring(vim.fn.line("."))]
  if path then return path_warning(path) end
  require("diffview.actions").worktree_overview_enter()
end

-- expand() follows 'shellslash' on Windows. Compare its result in the
-- same form as Git and Diffview, preserving literal backslashes on POSIX.
local function git_separators(path)
  if vim.fn.has("win32") == 1 then path = path:gsub("\\", "/") end
  return path
end

local function current_file()
  local name = api.nvim_buf_get_name(0)
  if require("config.util").is_file_buffer(0) and not name:match("^%a[%w+.-]+://") then
    return git_separators(name)
  end
end

local function safe_source(path)
  path = path or current_file() or git_separators(vim.fn.getcwd())
  if unsupported(path) or env_component(path) then
    path_warning(path)
    return false
  end
  return true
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
  -- The overview's bare-repo fallback otherwise spawns a missing executable.
  if vim.fn.executable("git") == 0 then return warn("Git is not on PATH") end
  if safe_source() then vim.cmd.DiffviewWorktreeOverview() end
end

-- Diffview expands both -C and path arguments with expand(). Quote at that
-- boundary, then use Git's literal pathspec so [ab] never selects a sibling.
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
    -- Only use Git magic when the file belongs to a Git checkout. Other
    -- adapters have different path grammars. -L uses a filename directly.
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
  local dir = literal(root)
  if not dir then return warn("Diffview cannot represent this worktree path literally") end
  return root, { "--adapter=git", "-C=" .. dir }
end

function M.staged()
  pending = nil
  local root, args = context()
  if not root then return end
  table.insert(args, "--cached")
  open(args)
end

-- Resolve one revision as argv. Diffview only receives a verified object
-- ID, never user input that could become a flag, range or Ex expression.
function M.compare(file_only)
  pending = nil
  local file = file_only and current_file() or nil
  if file_only and not file then return warn("Choose an ordinary named file to compare") end
  local root, args = context(file)
  if not root then return end
  local path = file and git_path(root, file)
  if file and not path then return warn("Diffview cannot represent this file path literally") end

  local request = origin(api.nvim_get_current_win())
  local cwd, name = vim.fn.getcwd(), api.nvim_buf_get_name(0)
  pending = request
  local function current()
    return pending == request
      and api.nvim_get_current_win() == request.win
      and api.nvim_get_current_buf() == request.buf
      and api.nvim_buf_get_name(0) == name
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
        if result.code ~= 0 or result.signal ~= 0 or not sha:match("^%x+$") then
          return warn(
            file_only and "Git could not resolve that commit"
              or "No merge base found. Check HEAD and the chosen revision."
          )
        end
        if file_only then
          vim.list_extend(args, { sha, "--", path })
        else
          table.insert(args, sha .. "..HEAD")
        end
        open(args)
      end)
    )
    if not ok then
      pending = nil
      warn("Could not start Git: " .. tostring(err))
    end
  end)
end

return M
