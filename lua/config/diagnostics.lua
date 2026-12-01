-- lua/config/diagnostics.lua
--
-- :DiagnosticDump  — write a snapshot of nvim's state (version, paths,
--                    swap/undo settings, recent :messages, active LSP
--                    clients, loaded buffers w/ treesitter state, swap
--                    files, scoper's scope and clangd filter state, DAP
--                    session, plugin list, tail of lsp.log) to a single
--                    timestamped file under stdpath("log").
--
-- Intended for "nvim is weird, hand the file to someone" scenarios. The
-- file is plain text, but read it before you share it: :messages and the
-- LSP log tails can contain file paths, source text and environment
-- values (the dump's first line says so too). The DAP adapter and launch
-- config receive key-based redaction (M.redact), which cannot recognize all
-- secrets, especially in command arguments; `:DiagnosticDump!` writes them as is.
--
-- When nvim is TOTALLY hung this command can't run (no input). The
-- workflow then is: force-kill, restart, run :DiagnosticDump in the
-- fresh nvim, and ALSO attach the previous lsp.log (it persists across
-- restarts — the dump points to it).

local M = {}

-- Save both live policies for this toggle cycle, including custom renderers.
-- Keeping the snapshot here lets a keymap reload finish the same cycle.
local previous_display
function M.toggle_virtual_lines()
  if previous_display then
    vim.diagnostic.config(previous_display)
    previous_display = nil
    vim.notify("Diagnostics: restored previous display", vim.log.levels.INFO)
  else
    local current = vim.diagnostic.config()
    previous_display =
      { virtual_text = current.virtual_text, virtual_lines = current.virtual_lines }
    vim.diagnostic.config({ virtual_text = false, virtual_lines = { current_line = true } })
    vim.notify("Diagnostics: virtual lines (wrapped, current line)", vim.log.levels.INFO)
  end
end

-- Capture the output of an ex command (e.g. :messages) as a string.
-- Wraps the nvim_exec2 quirks: pcall'd, returns a placeholder on error.
local function capture(cmd)
  local ok, result = pcall(vim.api.nvim_exec2, cmd, { output = true })
  if not ok then return "(failed to capture: " .. tostring(result) .. ")" end
  return result.output or ""
end

-- Return the last `max_bytes` of a file as a string, with a header line
-- noting we truncated. Used for log tails so a 200 MB clangd.log doesn't
-- end up appended to the report.
local function file_tail(path, max_bytes)
  max_bytes = max_bytes or 64 * 1024
  local stat = vim.uv.fs_stat(path)
  if not stat then return "(no file at " .. path .. ")" end
  -- Opening a FIFO for reading can block the editor indefinitely. Check
  -- before opening and use nonblocking mode where supported so replacement
  -- of the path between stat and open cannot strand the command either.
  if stat.type ~= "file" then return "(not a regular file: " .. path .. ")" end
  local flags = bit.bor(vim.uv.constants.O_RDONLY, vim.uv.constants.O_NONBLOCK or 0)
  local fd = vim.uv.fs_open(path, flags, 0)
  if not fd then return "(could not open " .. path .. ")" end
  stat = vim.uv.fs_fstat(fd)
  if not stat or stat.type ~= "file" then
    vim.uv.fs_close(fd)
    return "(not a regular file: " .. path .. ")"
  end
  local size = stat.size
  local body = vim.uv.fs_read(fd, max_bytes, math.max(0, size - max_bytes))
  vim.uv.fs_close(fd)
  if not body then return "(could not read " .. path .. ")" end
  if size > max_bytes then
    -- Drop a partial first line only if another line follows. A log with
    -- one huge line must still produce useful output, bounded by max_bytes.
    local newline = body:find("\n", 1, true)
    if newline and newline < #body then body = body:sub(newline + 1) end
  end
  local prefix = (size > max_bytes)
      and ("(showing last %d KiB of %d KiB)\n\n"):format(
        math.floor(max_bytes / 1024),
        math.floor(size / 1024)
      )
    or ""
  return prefix .. body
end

-- Keys whose values a DAP adapter or launch config shouldn't leak.
local SECRET =
  { "token", "secret", "passw", "pwd", "auth", "credential", "api_?key", "cookie", "private" }

local function secret_key(k)
  k = tostring(k):lower():gsub("-", "_")
  for _, pat in ipairs(SECRET) do
    if k:find(pat) then return true end
  end
  return false
end

-- A copy of `v` with the values of secret-looking keys, and every value
-- of an `env` table, replaced by "<redacted>". Keys stay, so the shape of
-- the config is still visible.
function M.redact(v, redact_all, ancestors)
  if type(v) ~= "table" then
    if redact_all and type(v) ~= "function" then return "<redacted>" end
    return v
  end
  ancestors = ancestors or {}
  local public, hidden = {}, {}
  local function copy(input, hide_all)
    if ancestors[input] then return "<cycle>", true end
    local cache = hide_all and hidden or public
    if cache[input] then return cache[input] end

    ancestors[input] = true
    local out, has_cycle = {}, false
    for k, val in pairs(input) do
      local hide = hide_all or secret_key(k)
      if type(val) == "table" then
        local child, cyclic = copy(val, hide or k == "env")
        out[k] = child
        if cyclic then has_cycle = true end
      else
        out[k] = hide and "<redacted>" or val
      end
    end
    ancestors[input] = nil
    -- A back-edge depends on the entry path. Only acyclic copies can be
    -- reused under a different parent with the same redaction policy.
    if not has_cycle then cache[input] = out end
    return out, has_cycle
  end
  return (copy(v, redact_all))
end

-- opts.raw: write the DAP section without redaction.
function M.dump(opts)
  opts = opts or {}
  local out = {
    "REVIEW BEFORE SHARING: :messages, the LSP log tails and the DAP config"
      .. " below can contain file paths, source text, environment values or tokens.",
  }
  local function section(title)
    table.insert(out, "\n===== " .. title .. " =====\n")
  end

  section("Generated")
  table.insert(out, os.date("%Y-%m-%d %H:%M:%S"))

  section("Version")
  table.insert(out, capture("version"))

  section("OS / paths")
  table.insert(
    out,
    ("Platform: %s"):format(
      vim.fn.has("win32") == 1 and "Windows" or vim.fn.has("mac") == 1 and "macOS" or "Unix-like"
    )
  )
  -- stylua: ignore start
  table.insert(out, ("stdpath('config') = %s"):format(vim.fn.stdpath("config")))
  table.insert(out, ("stdpath('data')   = %s"):format(vim.fn.stdpath("data")))
  table.insert(out, ("stdpath('log')    = %s"):format(vim.fn.stdpath("log")))
  table.insert(out, ("stdpath('cache')  = %s"):format(vim.fn.stdpath("cache")))
  table.insert(out, ("cwd               = %s"):format(vim.fn.getcwd()))
  -- stylua: ignore end

  section("Settings")
  for _, line in ipairs({
    ("NVIM_APPNAME = %s"):format(vim.env.NVIM_APPNAME or "(unset)"),
    ("swapfile = %s, directory = %s"):format(tostring(vim.o.swapfile), vim.o.directory),
    ("undofile = %s, undodir = %s"):format(tostring(vim.o.undofile), vim.o.undodir),
    ("updatetime = %d"):format(vim.o.updatetime),
    ("g:swap_guard = %s"):format(tostring(vim.g.swap_guard)),
    ("g:big_file_size = %s"):format(tostring(vim.g.big_file_size or "(default 1 MB)")),
    ("g:windows_tar_shim = %s"):format(tostring(vim.g.windows_tar_shim)),
    ("v:this_session = %s"):format(vim.v.this_session ~= "" and vim.v.this_session or "(none)"),
  }) do
    table.insert(out, line)
  end

  section(":messages (everything in the message history)")
  table.insert(out, capture("messages"))

  section("Active LSP clients")
  local clients = vim.lsp.get_clients()
  if #clients == 0 then
    table.insert(out, "(none)")
  else
    for _, c in ipairs(clients) do
      local bufs = c.attached_buffers or {}
      table.insert(
        out,
        ("- %s [id=%d] root=%s buffers=%d"):format(
          c.name,
          c.id,
          c.root_dir or "?",
          vim.tbl_count(bufs)
        )
      )
    end
  end

  section("Loaded buffers")
  -- Useful when the hang correlates with a particular file: a >100k-line
  -- buffer with treesitter active is a common cause. We also report
  -- whether big_file mode kicked in.
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then
      local name = vim.api.nvim_buf_get_name(buf)
      local ts_active = (vim.treesitter.highlighter.active or {})[buf] ~= nil
      table.insert(
        out,
        ("- buf %d: %s (ft=%s, lines=%d, ts=%s, big_file=%s)"):format(
          buf,
          name == "" and "<unnamed>" or vim.fn.fnamemodify(name, ":t"),
          vim.bo[buf].filetype == "" and "-" or vim.bo[buf].filetype,
          vim.api.nvim_buf_line_count(buf),
          tostring(ts_active),
          tostring(vim.b[buf].big_file == true)
        )
      )
    end
  end

  section("Swap files (as :SwapClean sees them)")
  local ok_swap, list, dirs = pcall(function()
    return require("config.autocmds.swap").inventory()
  end)
  if not ok_swap then
    table.insert(out, "(scan failed: " .. tostring(list) .. ")")
  else
    local counts = {}
    for _, s in ipairs(list) do
      counts[s.kind] = (counts[s.kind] or 0) + 1
    end
    local summary = {}
    for _, kind in ipairs({ "own", "live", "remote", "dirty", "clean", "empty", "unreadable" }) do
      if counts[kind] then table.insert(summary, ("%s=%d"):format(kind, counts[kind])) end
    end
    table.insert(
      out,
      ("%d in %s%s"):format(
        #list,
        table.concat(dirs, ", "),
        #summary > 0 and (" (" .. table.concat(summary, ", ") .. ")") or ""
      )
    )
    for i, s in ipairs(list) do
      if i > 20 then
        table.insert(out, ("… and %d more"):format(#list - 20))
        break
      end
      table.insert(
        out,
        ("- %-10s %s%s"):format(
          s.kind,
          s.fname or vim.fs.basename(s.swap),
          s.pid > 0 and (" (pid %d)"):format(s.pid) or ""
        )
      )
    end
  end

  section("Scoper")
  if not package.loaded["scoper"] then
    table.insert(out, "(scoper not loaded)")
  else
    local ok_sc, err = pcall(function()
      local snapshot = require("scoper").snapshot()
      local scope = snapshot.definition or { include = {}, exclude = {} }
      table.insert(
        out,
        ("root = %s\nenabled = %s, active = %s (%d include, %d exclude)"):format(
          snapshot.root,
          tostring(snapshot.enabled),
          snapshot.scope,
          #scope.include,
          #scope.exclude
        )
      )
      local lsp = package.loaded["scoper.lsp"]
      if not lsp then
        table.insert(out, "(scoper.lsp not loaded)")
        return
      end
      table.insert(out, "clangd integration = " .. vim.inspect(lsp.status()))
    end)
    if not ok_sc then table.insert(out, "(failed: " .. tostring(err) .. ")") end
  end

  section("DAP session")
  local ok_dap, dap_error = pcall(function()
    -- Inspection must not activate a previously unused debugger or its UI.
    local dap = package.loaded.dap
    local s = type(dap) == "table" and type(dap.session) == "function" and dap.session() or nil
    if not s then
      table.insert(out, "(no active session)")
      return
    end
    -- Heads-up first: adapter definitions and launch configs commonly
    -- embed environment blocks, tokens, or credential-bearing command
    -- lines, and this file's whole purpose is to be handed to someone.
    local function show(v)
      return vim.inspect(opts.raw and v or M.redact(v))
    end
    table.insert(
      out,
      opts.raw
          and "(NOTE: written as is (:DiagnosticDump!) — adapter/config below may embed env vars or secrets)"
        or "(env values and secret-looking keys redacted; :DiagnosticDump! writes them as is)"
    )
    table.insert(
      out,
      ("adapter=%s\nstopped_thread=%s\nconfig=%s"):format(
        show(s.adapter),
        tostring(s.stopped_thread_id),
        show(s.config)
      )
    )
  end)
  if not ok_dap then
    table.insert(out, "(debugger inspection failed: " .. tostring(dap_error) .. ")")
  end

  section("Plugins (lazy.nvim)")
  local ok_lazy, lazy_error = pcall(function()
    local lazy = package.loaded.lazy
    if type(lazy) ~= "table" or type(lazy.plugins) ~= "function" then
      table.insert(out, "(lazy not loaded)")
      return
    end
    for _, p in ipairs(lazy.plugins()) do
      table.insert(out, ("- %s%s"):format(p.name, p._ and p._.loaded and " [loaded]" or ""))
    end
  end)
  if not ok_lazy then
    table.insert(out, "(plugin inspection failed: " .. tostring(lazy_error) .. ")")
  end

  section("LSP log tail (last 64 KiB)")
  -- The LSP log is the highest-yield single artefact for diagnosing
  -- hangs — a misbehaving language server flooding requests or stuck on
  -- a slow operation shows up here in plain text.
  table.insert(out, file_tail(vim.lsp.log.get_filename(), 64 * 1024))

  -- The previous generation too: autocmds/lsplog.lua rotates lsp.log to
  -- lsp.log.old at startup once it passes retention.log_max_bytes (20 MiB
  -- by default), so after a hang and a
  -- restart the relevant lines are usually THERE, not in the fresh file.
  local old = vim.lsp.log.get_filename() .. ".old"
  if vim.uv.fs_stat(old) then
    section("Previous LSP log (lsp.log.old) tail (last 64 KiB)")
    table.insert(out, file_tail(old, 64 * 1024))
  end

  -- The log directory may not exist on a fresh nvim install — stdpath
  -- returns the path, doesn't create it. mkdir -p is a no-op if the
  -- directory already exists.
  local log_dir = vim.fn.stdpath("log")
  local made, mkdir_error = pcall(vim.fn.mkdir, log_dir, "p")
  if not made then
    vim.notify(
      ("Diagnostic dump FAILED to create %s: %s"):format(log_dir, mkdir_error),
      vim.log.levels.ERROR
    )
    return nil
  end

  -- Filename: timestamp at second resolution + PID, separating concurrent
  -- Neovim instances. Repeated dumps in the same second from one instance
  -- get a -2, -3, … suffix instead of overwriting an existing report.
  local base = ("%s/diagnostic_%s_%d"):format(log_dir, os.date("%Y%m%d_%H%M%S"), vim.uv.os_getpid())
  local dest, n = base .. ".txt", 1
  -- Reports can contain credentials. Claim the filename exclusively and
  -- request owner-only permissions on platforms with POSIX mode bits.
  local fd, err, code = vim.uv.fs_open(dest, "wx", 384)
  while not fd and code == "EEXIST" do
    n = n + 1
    dest = ("%s-%d.txt"):format(base, n)
    fd, err, code = vim.uv.fs_open(dest, "wx", 384)
  end
  if not fd then
    vim.notify(("Diagnostic dump FAILED to create %s: %s"):format(dest, err), vim.log.levels.ERROR)
    return nil
  end
  local body = table.concat(out, "\n") .. "\n"
  local written, write_error = vim.uv.fs_write(fd, body, 0)
  local closed, close_error = vim.uv.fs_close(fd)
  if written ~= #body or not closed then
    vim.notify(
      ("Diagnostic dump FAILED to complete %s: %s"):format(
        dest,
        write_error or close_error or "short write"
      ),
      vim.log.levels.ERROR
    )
    return nil
  end
  vim.notify(("Diagnostic dump → %s"):format(dest), vim.log.levels.INFO)
  return dest
end

vim.api.nvim_create_user_command("DiagnosticDump", function(cmd)
  M.dump({ raw = cmd.bang })
end, {
  bang = true,
  desc = "Write a diagnostic snapshot to stdpath('log') (! = DAP config unredacted)",
})

return M
