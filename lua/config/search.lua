-- Shared policy for config-owned search commands. Backends retain their own
-- advanced options; these helpers only resolve roots and literal directory names.
local M = {}

local function settings()
  return require("config.settings")
end

function M.root_policy(kind)
  return settings().get("search." .. kind .. "_root", settings().get("search.root", "cwd"))
end

function M.root(kind)
  return settings().resolve(M.root_policy(kind))
end

function M.visibility(backend, kind)
  -- Resolve project overlays once per invocation. Explicit false and empty
  -- lists override the shared policy, just as they do in settings.get.
  local search = settings().get("search")
  if type(search) ~= "table" then search = {} end
  local overrides = search[backend]
  local function policy(name, default)
    if type(overrides) == "table" and overrides[name] ~= nil then return overrides[name] end
    if search[name] ~= nil then return search[name] end
    return default
  end
  local excluded = policy("exclude_dirs")
  if excluded == nil then
    excluded = backend == "telescope" and { ".git", "node_modules" }
      or backend == "explorer" and { ".DS_Store", "thumbs.db", "node_modules" }
      or { ".git", ".jj" }
  end
  assert(type(excluded) == "table", "search.exclude_dirs must be a list of literal directory names")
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

-- Telescope appends its own visibility flags to find_files and adds
-- --hidden to both grep commands. Direct jobs and fzf need the full argv.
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

function M.telescope_options(kind, include_ignored)
  local policy = M.visibility("telescope", kind)
  if include_ignored then policy.respect_gitignore = false end
  return {
    cwd = M.root(kind),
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

function M.fzf_options(kind)
  local policy = M.visibility("fzf", kind)
  local opts = {
    cwd = M.root(kind),
    hidden = policy.hidden,
    no_ignore = not policy.respect_gitignore,
    follow = policy.follow_links,
    file_ignore_patterns = M.component_patterns(policy.exclude_dirs),
  }
  if kind == "find" then
    local command = M.find_command(policy)
    if command then
      local escape = require("fzf-lua.libuv").shellescape
      opts.cmd = table.concat(vim.tbl_map(escape, command), " ")
    end
  else
    local escape = require("fzf-lua.libuv").shellescape
    local args = {
      "--column",
      "--line-number",
      "--no-heading",
      "--color=always",
      "--smart-case",
      "--max-columns=4096",
    }
    for _, arg in ipairs(policy_args(policy, "rg")) do
      -- fzf-lua toggles bare flags in this shell string. Quote the glob tokens,
      -- which contain shell metacharacters and user-supplied directory names.
      args[#args + 1] = vim.startswith(arg, "--glob=") and escape(arg) or arg
    end
    -- Preserve the backend's required end marker: dash-leading queries remain patterns.
    args[#args + 1] = "-e"
    opts.rg_opts = table.concat(args, " ")
  end
  return opts
end

-- grug-far resolves deferred commands against whichever window is current;
-- even absolute prefills are made relative again by its pinned path parser.
-- Refuse a non-current root rather than imply durable cwd confinement.
function M.replace_accepts_root(root, cwd)
  cwd = vim.fs.normalize(cwd, { plain = true })
  local selected = vim.fs.normalize(root, { plain = true })
  if vim.fn.has("win32") == 1 then
    cwd, selected = cwd:lower(), selected:lower()
  end
  return cwd == selected
end

function M.replace_options(prefills)
  if not M.replace_accepts_root(M.root("replace"), vim.fn.getcwd()) then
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
