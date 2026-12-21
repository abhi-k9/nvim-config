-- Inspect the source buffer without calling format(), forcing a plugin load
-- or resolving a user's Lazy options. WorkspaceInfo shares the same snapshot.
local M = {}
local policy = require("config.format_policy")
local api = vim.api

-- Executable hints for shipped providers, not a filetype-to-formatter map.
-- Conform owns the actual selection, including project-local executables.
local commands = {
  stylua = "stylua",
  clang_format = "clang-format",
  ["clang-format"] = "clang-format",
  ruff_format = "ruff",
  ruff_organize_imports = "ruff",
  prettier = "prettier",
  prettierd = "prettierd",
  gofmt = "gofmt",
  goimports = "goimports",
  rustfmt = "rustfmt",
  shfmt = "shfmt",
  tombi = "tombi",
  trim_whitespace = false,
}

local function clean(value)
  return type(value) == "string" and (value:gsub("%c", " ")) or "unknown"
end

local function plain(t)
  return type(t) == "table" and getmetatable(t) == nil
end

local function save_status(data, opts)
  if not data.spec then return "host hook unavailable (Conform disabled or missing)" end
  if not plain(opts) then return "custom Lazy options, decided at load time" end
  local custom = policy.custom_save(opts)
  if custom then
    local kind = type(opts[custom]) == "function" and " callback" or " option"
    return "custom Conform " .. custom .. kind .. ", host hook skips"
  end
  if data.enabled ~= true then return "off (editing.format_on_save)" end
  if data.pause then return "paused (" .. data.pause .. ")" end
  if data.exclusion then return "skipped (" .. data.exclusion .. ")" end
  return "enabled (500 ms)"
end

local function add_names(data, entries)
  if not plain(entries) then return false end
  for _, name in ipairs(entries) do
    if type(name) ~= "string" then return false end
    data.tools[#data.tools + 1] = { name = name }
  end
  return true
end

local function can_probe(data, overrides)
  for _, tool in ipairs(data.tools) do
    local name = tool.name
    local override = overrides[name] or {}
    -- Even list_formatters_to_run can invoke these hooks. Only probe the
    -- shipped definitions or static commands, never a user condition.
    if
      not plain(override)
      or (override.cwd and override.cwd ~= policy.tombi_cwd)
      or override.inherit
      or override.format
      or (override.condition and override.condition ~= policy.has_node)
      or (override.command and type(override.command) ~= "string")
      or (commands[name] == nil and not (override.command and override.inherit == false))
    then
      return false
    end
    tool.command = override.command or commands[name]
    tool.node = override.condition == policy.has_node
  end
  return true
end

local function preview(data, config, live)
  if not plain(config) or not plain(config.formatters_by_ft) then return "options unresolved" end
  if not live and not data.resolved and not config.default_format_opts then
    return "partial Lazy declaration"
  end
  local by_ft, ft = config.formatters_by_ft, data.ft
  local entries = by_ft[ft]
  -- Only preview unambiguous declarations. Compound filetype matching and
  -- user selectors belong to Conform, so don't guess which callback wins.
  if not entries or plain(entries) and not next(entries) then
    if ft:find(".", 1, true) then return "compound filetype" end
    entries = by_ft._ or {}
  end
  local defaults, overrides = config.default_format_opts or {}, config.formatters or {}
  if not plain(entries) or not plain(defaults) or not plain(overrides) then
    return "dynamic filetype or options"
  end
  local first = entries.stop_after_first
  if first == nil then first = defaults.stop_after_first end
  data.first = first == true
  data.lsp = clean(entries.lsp_format or defaults.lsp_format or "never")
  data.restricted = entries.name ~= nil or entries.id ~= nil
  -- Preserve the declared order even when a single dynamic entry makes
  -- Conform's whole plan unsafe to query.
  if not add_names(data, entries) or not add_names(data, by_ft["*"] or {}) then
    return "dynamic formatter list"
  end
  if entries.filter or defaults.filter then return "custom LSP filter" end
  if not can_probe(data, overrides) then return "custom or dynamic formatter" end
  if live then
    -- Reuse the public plan rather than interpreting fallback or stop rules.
    local plan, lsp = live.list_formatters_to_run(data.buf)
    local names, selected = {}, {}
    for _, item in ipairs(plan) do
      names[#names + 1] = clean(item.name)
      selected[item.name] = item
    end
    if lsp then table.insert(names, data.lsp == "last" and #names + 1 or 1, "LSP") end
    data.plan = #names > 0 and table.concat(names, " → ") or "nothing available"
    for _, tool in ipairs(data.tools) do
      local info = selected[tool.name] or live.get_formatter_info(tool.name, data.buf)
      tool.available, tool.command = info.available, tool.command and info.command or nil
    end
  end
end

local function tool_status(tool, live)
  if tool.node and not policy.has_node() then
    tool.missing = "Node missing"
    return "unavailable (Node missing)"
  end
  if not tool.command then return "built-in" end
  local command = clean(tool.command)
  local available = tool.available
  if not live then
    available = vim.fn.executable(command) == 1
    if not available then tool.missing = "not on PATH" end
    if tool.node then
      return command
        .. (available and " available" or " missing")
        .. " on PATH (local install may win)"
    end
  end
  return command .. (available and " available" or " unavailable")
end

function M.snapshot(buf)
  local bo = vim.bo[buf]
  local specs = require("config.plugin_spec")
  local spec = specs.find("conform.nvim")
  local opts, resolved
  if spec then
    opts, resolved = specs.peek_options(spec)
  end
  local live = package.loaded.conform
  if type(live) ~= "table" then live = nil end
  local data = {
    buf = buf,
    ft = bo.filetype,
    modified = bo.modified,
    spec = spec ~= nil,
    loaded = live ~= nil,
    resolved = resolved,
    enabled = require("config.settings").get("editing.format_on_save", false),
    exclusion = policy.exclusion(buf),
    pause = policy.paused(buf),
    global_pause = not not vim.g.disable_autoformat,
    buffer_pause = not not vim.b[buf].disable_autoformat,
    clients = {},
    tools = {},
  }
  for _, client in ipairs(require("config.lsp_format").clients(buf)) do
    data.clients[#data.clients + 1] = clean(client.name)
  end
  data.save = save_status(data, opts)
  local ok, reason = pcall(preview, data, live or opts, live)
  if not ok or reason then
    for _, tool in ipairs(data.tools) do
      tool.status = "availability not checked"
    end
    data.plan = "undetermined (" .. (ok and reason or "formatter API unavailable") .. ")"
  else
    for _, tool in ipairs(data.tools) do
      tool.status = tool_status(tool, live)
    end
  end
  return data
end

function M.summary(data)
  local names = {}
  for _, tool in ipairs(data.tools) do
    names[#names + 1] = clean(tool.name) .. (tool.missing and " (" .. tool.missing .. ")" or "")
  end
  local selected = data.plan
    or (
      "configured "
      .. (#names > 0 and table.concat(names, data.first and " or " or " → ") or "none")
    )
  return {
    "  " .. selected .. (data.lsp and " | LSP " .. data.lsp or ""),
    "  On save: " .. data.save,
  }
end

local markers = {
  stylua = { ".stylua.toml", "stylua.toml" },
  ["clang-format"] = { ".clang-format", "_clang-format" },
  ruff = { ".ruff.toml", "ruff.toml", "pyproject.toml" },
  prettier = {
    ".prettierrc",
    ".prettierrc.json",
    ".prettierrc.js",
    ".prettierrc.yml",
    ".prettierrc.yaml",
    ".prettierrc.toml",
    ".prettierrc.json5",
    ".prettierrc.ts",
    ".prettierrc.cts",
    ".prettierrc.mts",
    ".prettierrc.cjs",
    ".prettierrc.mjs",
    "prettier.config.ts",
    "prettier.config.cts",
    "prettier.config.mts",
    "prettier.config.js",
    "prettier.config.cjs",
    "prettier.config.mjs",
    "package.json",
  },
  rustfmt = { "rustfmt.toml", ".rustfmt.toml" },
  tombi = require("config.tool_intent").tombi_markers,
}

local function project_files(lines, data)
  local buf = data.buf
  if not require("config.util").is_file_buffer(buf) then return end
  local dir = vim.fs.dirname(api.nvim_buf_get_name(buf))
  local function nearest(files)
    local path = vim.fs.find(files, { path = dir, upward = true, type = "file" })[1]
    return path and clean(path) or "none found"
  end
  if data.ft == "c" or data.ft == "cpp" then
    local ok, style = pcall(require("config.clang_policy").style, api.nvim_buf_get_name(buf), true)
    if style or not ok then lines[#lines + 1] = "  :ClangFormatFile (Conform): " .. clean(style) end
  end
  lines[#lines + 1] = "Nearby files (candidates only)"
  local editorconfig = policy.editorconfig(dir)
  lines[#lines + 1] = "  EditorConfig: " .. (editorconfig and clean(editorconfig) or "none found")
  local seen = {}
  for _, tool in ipairs(data.tools) do
    local key = tool.name == "prettierd" and "prettier" or commands[tool.name]
    if key == "shfmt" then
      lines[#lines + 1] = "  shfmt default: "
        .. (editorconfig and "omit -ci for EditorConfig" or "add -ci")
    end
    if markers[key] and not seen[key] then
      lines[#lines + 1] = "  " .. key .. ": " .. nearest(markers[key])
      seen[key] = true
    end
  end
end

function M.lines(data)
  local function flag(value)
    return value and "on" or "off"
  end
  local enabled = type(data.enabled) == "boolean" and flag(data.enabled) or "invalid (off)"
  local lines = {
    "Filetype: "
      .. (data.ft ~= "" and clean(data.ft) or "(unset)")
      .. (data.modified and " • unsaved edits" or ""),
    "Save eligibility: " .. (data.exclusion or "eligible"),
    "",
    "On save: " .. data.save,
    "  editing.format_on_save: " .. enabled,
    "  Pauses: global " .. flag(data.global_pause) .. ", buffer " .. flag(data.buffer_pause),
    data.spec and "  :FormatToggle (buffer) | :FormatToggle! (global)"
      or "  Host pause commands unavailable.",
    "",
    "Manual <leader>cf • whole buffer",
    "  Conform: "
      .. (
        data.loaded and "loaded"
        or data.spec and "not loaded, preview only"
        or "disabled or unavailable"
      ),
  }
  if not data.loaded and data.spec and not data.resolved then
    lines[#lines + 1] = "  Lazy overrides may change this list."
  end
  if data.first ~= nil then
    lines[#lines + 1] = "  stop_after_first: "
      .. tostring(data.first)
      .. (data.first and " (first available)" or " (available tools in order)")
  end
  local node
  for i, tool in ipairs(data.tools) do
    node = node or tool.node
    local name = clean(tool.name)
    local label = vim.startswith(tool.status, name .. " ") and tool.status
      or name .. " — " .. tool.status
    lines[#lines + 1] = ("  %d. %s"):format(i, label)
  end
  if node then
    lines[#lines + 1] =
      "  Node version unchecked here. See :checkhealth config for Mason requirements."
  end
  if data.lsp then
    local hint = ({
      fallback = "if no tool is available",
      prefer = "instead of tools when available",
      never = "external tools only",
    })[data.lsp]
    lines[#lines + 1] = "  LSP policy: " .. data.lsp .. (hint and " (" .. hint .. ")" or "")
  end
  if data.restricted then lines[#lines + 1] = "  Conform restricts clients by name or ID." end
  if data.plan then lines[#lines + 1] = "  Plan: " .. data.plan end
  if data.plan == "nothing available" then
    lines[#lines + 1] = "  Check executable paths and :checkhealth vim.lsp."
  end
  if not data.loaded and data.spec then
    lines[#lines + 1] = "  :ConformInfo loads Conform for runtime checks."
  end
  lines[#lines + 1] = "Direct LSP <leader>lf: "
    .. (#data.clients > 0 and table.concat(data.clients, " → ") or "no formatting clients")
  lines[#lines + 1] = ""
  project_files(lines, data)
  local ec = vim.b[data.buf].editorconfig
  local trim = type(ec) == "table" and ec.trim_trailing_whitespace
  lines[#lines + 1] = "EditorConfig trim_trailing_whitespace: "
    .. (type(ec) == "table" and trim ~= nil and clean(tostring(trim)) or "unset")
  lines[#lines + 1] = "Separate host trim: " .. (policy.trim_skip(data.buf, true) or "enabled")
  return lines
end

function M.show(win, buf)
  win = win or api.nvim_get_current_win()
  if not buf and api.nvim_win_is_valid(win) then buf = api.nvim_win_get_buf(win) end
  local lines
  if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= buf then
    lines = { "Original window closed or changed buffers. Run :FormatInfo again." }
  else
    lines = api.nvim_win_call(win, function()
      return M.lines(M.snapshot(buf))
    end)
  end
  return require("config.readonly").open(lines, {
    title = "Format info",
    footer = " q / Esc: close | r: refresh | /: search ",
    short_footer = " q close r refresh ",
    actions = {
      r = {
        desc = "Refresh original formatting context",
        run = function()
          M.show(win, buf)
        end,
      },
    },
  })
end
return M
