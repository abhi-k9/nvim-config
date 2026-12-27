-- Scoper resolves the build. Its full snapshot adds scope and diagnostic
-- information that build_status() deliberately omits. Read both on events
-- so a redraw needs only the finished string.
local M = {}
local cached, pending, owner, selected, scope_prefix

local path_key = require("config.util").lexical_key

local function label_for_path(root, path, leaf)
  -- A Windows selection can also come from a saved profile. For a POSIX
  -- root, a backslash belongs to the name, even right after the root prefix.
  if root:match("^%a:") or root:sub(1, 2) == [[\\]] then
    root, path = root:gsub("\\", "/"), path:gsub("\\", "/")
  end
  local directory = vim.fs.dirname(path)
  local parent = path_key(directory):gsub("/$", "")
  root = path_key(root):gsub("/$", "")
  if parent ~= root and not vim.startswith(parent, root .. "/") then return "DB:external" end

  -- The conventional filename identifies its directory. Named databases
  -- can represent different builds side by side in the same folder.
  local standard = vim.fs.basename(path) == "compile_commands.json"
  if standard and parent == root then return "DB:root" end
  leaf = leaf or vim.fs.basename(standard and directory or path)
  if #leaf > 20 or not leaf:match("^[%w_.+-]+$") or leaf == "." or leaf == ".." then
    return "DB:selected"
  end
  return (standard and "dir:" or "db:") .. leaf
end

local function build(snapshot, hint)
  local status = snapshot.lsp or {}
  local selection = status.selection or {}
  local path = selection.path
  -- In native and disabled modes Scoper keeps the inspector's selection
  -- without resolving a database for clangd. Do not infer a live build.
  if status.mode == "native" or status.mode == "disabled" then
    return snapshot.database and "DB:saved" or ""
  end
  if selection.ambiguous then return "DB:?" end
  if status.reason == "invalid_database" or status.freshness == "stale" then return "DB:!", path end
  if not path then return selection.requested and "DB:!" or "", selection.requested end
  -- A cached hint is safe to display only for the current selection.
  local leaf = hint and hint.resolved == path and hint.label
  return label_for_path(snapshot.root, path, leaf), path
end

local function read_status(scoper)
  -- The snapshot resolves the selection. Read the cached label afterwards.
  local snapshot = scoper.status_snapshot()
  return snapshot, scoper.build_status and scoper.build_status()
end

local function update()
  cached, owner, selected = nil, nil, nil
  if pending or vim.o.columns < 100 then return end
  pending = true
  vim.schedule(function()
    pending = false
    local scoper = package.loaded.scoper
    if type(scoper) ~= "table" or not scoper.status_snapshot then return end
    local ok, snapshot, hint = pcall(read_status, scoper)
    if not ok or pending then return end
    local parts = {}
    if snapshot.enabled then table.insert(parts, scope_prefix .. snapshot.scope) end
    local label, path = build(snapshot, hint)
    selected = path and path_key(path)
    if label ~= "" then table.insert(parts, label) end
    cached, owner = table.concat(parts, "  "):gsub("%%", "%%%%"), scoper
  end)
end

-- Statusline callbacks run under textlock. A delayed click must never open
-- private commands for a different buffer or steal focus from another tab.
function M.on_click(_, button)
  if button ~= "l" and button ~= "r" then return end
  local api = vim.api
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local file = api.nvim_buf_get_name(buf)
  vim.schedule(function()
    if win ~= api.nvim_get_current_win() or buf ~= api.nvim_get_current_buf() then return end
    -- :file can repurpose a buffer without changing its number.
    if button == "r" and api.nvim_buf_get_name(buf) ~= file then return end
    if button == "r" then
      vim.cmd.ClangCompileInfo()
    elseif vim.fn.exists(":ScoperShow") == 2 then
      vim.cmd.ScoperShow()
    end
  end)
end

function M.setup(icons)
  scope_prefix = icons and "◎ " or "scope "
  local group = vim.api.nvim_create_augroup("config_build_label", { clear = true })
  local function on(event, pattern, callback)
    vim.api.nvim_create_autocmd(
      event,
      { group = group, pattern = pattern, callback = callback or update }
    )
  end
  on("User", "ScoperChanged")
  on("VimResized", "*", function()
    if not cached then update() end
  end)
  -- A named database can be selected before it exists. Do not re-run
  -- discovery for writes to unrelated project settings or lockfiles.
  on("BufWritePost", "*.json", function(ev)
    local path = path_key(ev.match)
    if path == selected or vim.fs.basename(path) == "compile_commands.json" then update() end
  end)
  on("LspAttach", "*", function(ev)
    local client = vim.lsp.get_client_by_id(ev.data.client_id)
    if client and client.name == "clangd" then update() end
  end)
  update()
  return function()
    if not cached or owner ~= package.loaded.scoper then return "" end
    return cached
  end
end

return M
