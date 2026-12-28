-- Use GitBrowse's public URL formatter only. Its interactive entry point
-- can display raw remotes, use a branch, or interpret a hash under the cursor.
local util = require("config.util")
local api = vim.api
local current
local hosts = { ["github.com"] = true, ["gitlab.com"] = true, ["bitbucket.org"] = true }

local function warn(message)
  vim.notify(message, vim.log.levels.WARN)
end

local function repository(remote)
  -- Discard userinfo before any picker or notification. Reject unknown
  -- schemes, ports, URL parameters, escapes and ambiguous path components.
  local authority, path = remote:match("^https://([^/]+)/(.+)$")
  if not authority then
    authority, path = remote:match("^ssh://git@([^/]+)/(.+)$")
  end
  if not authority then
    authority, path = remote:match("^git@([^:]+):(.+)$")
  end
  if not authority then return end
  local host = authority:gsub("^.*@", ""):lower()
  path = path:gsub("%.git$", "")
  if
    not hosts[host]
    or not path:match("^[%w_.-]+/[%w_./-]+$")
    or path:find("//")
    or path:sub(-1) == "/"
  then
    return
  end
  for part in path:gmatch("[^/]+") do
    if part == "." or part == ".." then return end
  end
  return "https://" .. host .. "/" .. path
end

local function deliver(url, open)
  if open then
    local opts = {}
    if vim.fn.has("win32") == 1 then
      opts.cmd = { "rundll32.exe", "url.dll,FileProtocolHandler" }
    end
    local ok, job = pcall(vim.ui.open, url, opts)
    if not ok or not job then warn("Could not open permalink") end
    return
  end
  if vim.fn.has("clipboard") == 1 then
    local ok, code = pcall(vim.fn.setreg, "+", url, "v")
    if ok and code == 0 then return vim.notify("Permalink copied to clipboard") end
  end
  vim.fn.setreg("0", url, "v")
  vim.notify('Permalink in register 0 (paste with "0p). Clipboard unavailable.')
end

return function(open)
  current = nil
  if not util.is_file_buffer(0) then return warn("Choose a file tracked by Git") end
  local buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
  local file, tick = api.nvim_buf_get_name(buf), api.nvim_buf_get_changedtick(buf)
  local first, last = vim.fn.line("."), vim.fn.line(".")
  if vim.fn.mode():match("^[vV\22]") then
    local anchor = vim.fn.line("v")
    first, last = math.min(first, anchor), math.max(last, anchor)
    vim.cmd.normal({ args = { vim.keycode("<Esc>") }, bang = true })
  end
  local fields = { line_start = first, line_end = last }
  current = fields
  local function valid()
    return current == fields
      and win == api.nvim_get_current_win()
      and buf == api.nvim_get_current_buf()
      and api.nvim_buf_get_name(buf) == file
      and api.nvim_buf_get_changedtick(buf) == tick
  end

  -- Only local plumbing. Disable partial-clone fetches and avoid diff,
  -- attributes, credential helpers and clean filters even for dirty files.
  local function git(args, failure, done)
    local argv = vim.list_extend({ "git", "--literal-pathspecs", "-C", vim.fs.dirname(file) }, args)
    local ok = pcall(
      vim.system,
      argv,
      { env = { GIT_NO_LAZY_FETCH = "1", GIT_TERMINAL_PROMPT = "0" }, timeout = 5000 },
      vim.schedule_wrap(function(result)
        if not valid() then return end
        if not util.process_ok(result) then return warn(failure) end
        done(result.stdout)
      end)
    )
    if not ok then warn("Git is unavailable") end
  end

  local function choose(data)
    local repos, seen = {}, {}
    -- git config -z separates each key from its URL with a newline.
    for record in data:gmatch("[^%z]+") do
      local remote = record:match("^[^\n]+\n([^%c]+)$")
      local repo = remote and repository(remote)
      if repo and not seen[repo] then
        seen[repo] = true
        table.insert(repos, repo)
      end
    end
    local function selected(repo)
      if current ~= fields then return end
      local active = valid()
      current = nil
      if not active or not seen[repo] then return end
      local url = require("snacks.gitbrowse").get_url(repo, fields, { what = "permalink" })
      if url == repo then return warn("Unsupported permalink provider") end
      deliver(url, open)
    end
    if #repos == 0 then return warn("No supported Git remote for a permalink") end
    if #repos == 1 then return selected(repos[1]) end
    vim.ui.select(repos, { prompt = "Permalink repository" }, selected)
  end

  local filename = vim.fs.basename(file)
  local function tracked(record)
    local blob, path = record:match("^100%d+ blob (%x+)\t(.-)%z$")
    if not blob then return warn("No regular file at this path in HEAD") end
    fields.file = path:gsub("[^%w_./~-]", function(byte)
      return ("%%%02X"):format(byte:byte())
    end)
    git(
      { "hash-object", "--no-filters", "--", filename },
      "Cannot verify working file",
      function(hash)
        if vim.bo[buf].modified or vim.trim(hash) ~= blob then
          warn("Permalink uses HEAD. Local bytes differ or are unsaved and lines may not match.")
        end
        git(
          { "config", "--local", "--no-includes", "--null", "--get-regexp", "^remote\\..*\\.url$" },
          "No local Git remotes",
          choose
        )
      end
    )
  end
  git({ "rev-parse", "--verify", "HEAD^{commit}" }, "No local Git commit", function(hash)
    fields.commit = vim.trim(hash)
    git(
      { "ls-tree", "--full-name", "-z", fields.commit, "--", filename },
      "Cannot inspect HEAD",
      tracked
    )
  end)
end
