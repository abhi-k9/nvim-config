-- Scoper owns selection and may probe the project during status_snapshot().
-- A redraw reads only the final string. Coalesce setup, project and LSP events
-- and drop the previous project's label before yielding to the editor.
local M = {}
local cached, pending, owner

local function build(snapshot)
  local status = snapshot.lsp or {}
  local selection = status.selection or {}
  if selection.ambiguous then return "DB:?" end
  if status.reason == "invalid_database" or status.freshness == "stale" then return "DB:!" end
  if not selection.path then return selection.requested and "DB:!" or "" end
  -- The selected directory is a hint, not a verified CMake configuration.
  -- Never expose a project or external directory name, or statusline codes.
  local parent = vim.fs.dirname(selection.path:gsub("\\", "/"))
  local root = snapshot.root:gsub("\\", "/"):gsub("/$", "")
  if parent == root then return "DB:root" end
  if not vim.startswith(parent, root .. "/") then return "DB:external" end
  local leaf = vim.fs.basename(parent)
  if #leaf > 20 or not leaf:match("^[%w_.+-]+$") or leaf == ".." then return "DB:selected" end
  return "dir:" .. leaf
end

local function update()
  cached, owner = nil, nil
  if pending or vim.o.columns < 100 then return end
  pending = true
  vim.schedule(function()
    pending = false
    local scoper = package.loaded.scoper
    if type(scoper) ~= "table" or not scoper.status_snapshot then return end
    local ok, snapshot = pcall(scoper.status_snapshot)
    if not ok or pending then return end
    local parts = {}
    if snapshot.enabled then table.insert(parts, "◎ " .. snapshot.scope) end
    local label = build(snapshot)
    if label ~= "" then table.insert(parts, label) end
    cached, owner = table.concat(parts, "  "):gsub("%%", "%%%%"), scoper
  end)
end

function M.setup(icons)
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
  on("BufWritePost", "compile_commands.json")
  on("LspAttach", "*", function(ev)
    local client = vim.lsp.get_client_by_id(ev.data.client_id)
    if client and client.name == "clangd" then update() end
  end)
  update()
  return function()
    if not cached or owner ~= package.loaded.scoper then return "" end
    if not icons then return (cached:gsub("^◎ ", "scope ")) end
    return cached
  end
end

return M
