-- Resolve search roots and visibility rules for the file picker, grep,
-- Neo-tree and replace commands. Keep plugin-specific flags here so the
-- same exclude_dirs setting works with ripgrep, fd and Telescope.
local M = {}

local function settings()
  return require("config.settings")
end

-- Capture one effective settings table per request. Never reuse it after
-- a project switch or a settings change.
function M.snapshot()
  local search = settings().get("search")
  return type(search) == "table" and search or {}
end

function M.root_policy(kind, search)
  search = search or M.snapshot()
  local chosen = search[kind .. "_root"]
  if chosen ~= nil then return chosen end
  if search.root ~= nil then return search.root end
  return "cwd"
end

function M.root(kind, search)
  return settings().resolve(M.root_policy(kind, search))
end

function M.visibility(backend, kind, search)
  search = search or M.snapshot()
  local overrides = search[backend]
  -- Prefer the backend's own setting, including false or an empty list.
  -- The alternate picker also accepts the older search.fzf fields.
  local function policy(name, default)
    local value, path = search[name], "search." .. name
    if type(overrides) == "table" and overrides[name] ~= nil then
      value, path = overrides[name], "search." .. backend .. "." .. name
    elseif backend == "alternate" and type(search.fzf) == "table" and search.fzf[name] ~= nil then
      value, path = search.fzf[name], "search.fzf." .. name
    end
    if value == nil then return default end
    -- JSON null and the string "false" are both truthy in Lua. Never let
    -- malformed settings opt into broader traversal or break plugin loading.
    if type(default) == "boolean" then
      if type(value) == "boolean" then return value end
      vim.notify_once(path .. " must be a boolean. Using the default.", vim.log.levels.WARN)
    elseif type(value) == "table" and vim.islist(value) then
      return value
    else
      vim.notify_once(
        path .. " must be a list of directory names. Using the default.",
        vim.log.levels.WARN
      )
    end
    return default
  end
  local excluded = policy(
    "exclude_dirs",
    backend == "telescope" and { ".git", "node_modules" }
      or backend == "explorer" and { ".DS_Store", "thumbs.db", "node_modules" }
      or { ".git", ".jj" }
  )
  local names = {}
  for _, name in ipairs(excluded) do
    if type(name) == "string" and name ~= "" and not name:find("[/\\\r\n]") then
      names[#names + 1] = name
    end
  end
  return {
    hidden = policy("hidden", kind == "find" or backend == "explorer"),
    respect_gitignore = policy("respect_gitignore", backend ~= "explorer"),
    follow_links = policy("follow_links", false),
    exclude_dirs = names,
  }
end

-- Match complete directories anywhere in a path. Escape each name for
-- Lua patterns here and for command-line globs in directory_glob below.
function M.component_patterns(names)
  local out = {}
  local separator = vim.fn.has("win32") == 1 and "[/\\]" or "/"
  for _, name in ipairs(names) do
    local escaped = name:gsub("([^%w])", "%%%1")
    out[#out + 1] = "^" .. escaped .. separator
    out[#out + 1] = separator .. escaped .. separator
  end
  return out
end

local function directory_glob(name)
  return "**/" .. name:gsub("([*?%[%]{}\\])", "\\%1") .. "/**"
end

-- Telescope adds its own visibility flags to find_files and handles
-- --hidden for grep. Direct calls to rg or fd need all flags here.
local function policy_args(policy, executable, telescope_kind)
  local args = {}
  if not telescope_kind and policy.hidden then args[#args + 1] = "--hidden" end
  if telescope_kind ~= "find" then
    if not policy.respect_gitignore then args[#args + 1] = "--no-ignore" end
    if policy.follow_links then args[#args + 1] = "--follow" end
  end
  for _, name in ipairs(policy.exclude_dirs) do
    local glob = directory_glob(name)
    if executable == "rg" then
      args[#args + 1] = "--glob=!" .. glob
    else
      args[#args + 1] = "--exclude"
      args[#args + 1] = glob
    end
  end
  return args
end

function M.find_command(policy, telescope_kind)
  if vim.fn.executable("rg") == 1 then
    return vim.list_extend(
      { "rg", "--files", "--color=never" },
      policy_args(policy, "rg", telescope_kind)
    )
  end
  for _, executable in ipairs({ "fd", "fdfind" }) do
    if vim.fn.executable(executable) == 1 then
      return vim.list_extend(
        { executable, "--type", "f", "--color", "never" },
        policy_args(policy, executable, telescope_kind)
      )
    end
  end
end

function M.telescope_options(kind, include_ignored, search, profile)
  search = search or M.snapshot()
  local policy = M.visibility(profile or "telescope", kind, search)
  if include_ignored then policy.respect_gitignore = false end
  return {
    cwd = M.root(kind, search),
    hidden = policy.hidden,
    no_ignore = not policy.respect_gitignore,
    follow = policy.follow_links,
    file_ignore_patterns = M.component_patterns(policy.exclude_dirs),
    find_command = kind == "find" and M.find_command(policy, "find") or nil,
    additional_args = kind == "grep" and function()
      return policy_args(policy, "rg", "grep")
    end or nil,
  }
end

-- grug-far makes even absolute paths relative to the current window.
-- It can run later, after the user changes windows. Only offer replace
-- when the selected root matches the current working directory.
function M.replace_accepts_root(root, cwd)
  return require("config.util").same_directory_path(root, cwd) and vim.fn.isdirectory(root) == 1
end

function M.replace_options(prefills)
  local ok, root = pcall(M.root, "replace")
  if not ok then
    vim.notify("Cannot resolve replacement root: " .. tostring(root), vim.log.levels.WARN)
    return nil
  end
  -- grug-far calls getcwd() when spawning rg. Inside nvim_win_call that
  -- can differ from the source window's directory even for a "cwd" policy.
  local cwd = vim.fn.getcwd(0, 0)
  if cwd ~= vim.fn.getcwd() or not M.replace_accepts_root(root, cwd) then
    vim.notify(
      "Search/replace cannot preserve a different root with this grug-far version. "
        .. "Change the working directory explicitly before opening it.",
      vim.log.levels.WARN
    )
    return nil
  end
  return { prefills = vim.deepcopy(prefills or {}) }
end

return M
