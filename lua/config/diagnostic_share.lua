-- Build :DiagnosticShare from fixed labels, counts and booleans. Never
-- collect a full dump and try to scrub it afterwards. Even filetypes,
-- client names and exception messages can contain project-specific text.
local api = vim.api
local filetypes = {
  "c",
  "cpp",
  "cmake",
  "cuda",
  "go",
  "java",
  "javascript",
  "javascriptreact",
  "json",
  "jsonc",
  "lua",
  "markdown",
  "python",
  "rust",
  "sh",
  "text",
  "toml",
  "typescript",
  "typescriptreact",
  "vim",
  "yaml",
  "zsh",
}
local servers = {
  "bashls",
  "clangd",
  "cssls",
  "html",
  "jsonls",
  "lua_ls",
  "marksman",
  "pyright",
  "ruff",
  "rust_analyzer",
  "taplo",
  "ts_ls",
  "yamlls",
}
local tools =
  { "git", "rg", "fd", "tree-sitter", "clangd", "clang-format", "cmake", "python3", "node" }

-- Check module presence only. Never resolve plugin options, inspect
-- repository metadata or ask a debugger for the current launch.
local plugins = {
  ["auto-session"] = "auto-session",
  ["blink.cmp"] = "blink.cmp",
  ["diffview-plus.nvim"] = "diffview",
  ["lazy.nvim"] = "lazy",
  ["neo-tree.nvim"] = "neo-tree",
  ["nvim-dap"] = "dap",
  ["plenary.nvim"] = "plenary",
  ["scoper-lua"] = "scoper",
  ["telescope.nvim"] = "telescope",
  ["trouble.nvim"] = "trouble",
}

local function yes(value)
  return value and "yes" or "no"
end

local function platform()
  if vim.fn.has("win32") == 1 then return "Windows" end
  if vim.fn.has("mac") == 1 then return "macOS" end
  if vim.fn.has("linux") == 1 then return "Linux" end
  return "other"
end

local function summarize(counts)
  local items = {}
  for label, count in pairs(counts) do
    items[#items + 1] = ("%s=%d"):format(label, count)
  end
  table.sort(items)
  return #items > 0 and table.concat(items, ", ") or "none"
end

local function add(counts, allowed, name)
  local label = "other"
  for _, known in ipairs(allowed) do
    if name == known then
      label = known
      break
    end
  end
  counts[label] = (counts[label] or 0) + 1
end

local function buffers()
  local all, types = api.nvim_list_bufs(), {}
  local loaded, modified, large = 0, 0, 0
  -- Bound option lookups even after a very long session. Mark partial
  -- counts explicitly so readers do not mistake a sample for the total.
  local limit = math.min(#all, 4096)
  for i = 1, limit do
    local buf = all[i]
    if api.nvim_buf_is_loaded(buf) then
      loaded = loaded + 1
      if vim.bo[buf].modified then modified = modified + 1 end
      if vim.b[buf].big_file == true then large = large + 1 end
      add(types, filetypes, vim.bo[buf].filetype)
    end
  end
  return ("total=%d, sampled=%d, loaded=%d, modified=%d, large=%d\nLoaded filetypes: %s"):format(
    #all,
    limit,
    loaded,
    modified,
    large,
    summarize(types)
  )
end

local function clients()
  if not package.loaded["vim.lsp"] then return "none" end
  local active, counts = vim.lsp.get_clients(), {}
  for i = 1, 256 do
    local client = rawget(active, i)
    if not client then break end
    add(counts, servers, rawget(client, "name"))
  end
  return summarize(counts) .. (rawget(active, 257) and " (first 256 only)" or "")
end

local function diagnostics()
  -- The public count API avoids copying message text and diagnostic payloads.
  local counts = package.loaded["vim.diagnostic"] and vim.diagnostic.count() or {}
  local result = {}
  for i, label in ipairs({ "errors", "warnings", "info", "hints" }) do
    local n = rawget(counts, i) or 0
    assert(type(n) == "number" and n >= 0 and n % 1 == 0)
    result[#result + 1] = ("%s=%d"):format(label, n)
  end
  return table.concat(result, ", ")
end

local function modules()
  local names = {}
  for name, module in pairs(plugins) do
    if rawget(package.loaded, module) then names[#names + 1] = name end
  end
  table.sort(names)
  return #names > 0 and table.concat(names, ", ") or "none"
end

local function available()
  local status = {}
  for _, tool in ipairs(tools) do
    status[#status + 1] = tool .. "=" .. yes(vim.fn.executable(tool) == 1)
  end
  return table.concat(status, ", ")
end

return function()
  local version = vim.version()
  local out = {
    "REVIEW BEFORE SHARING. Versions, features and counts can identify a setup.",
    ("Neovim: %d.%d.%d"):format(version.major, version.minor, version.patch),
    "Platform: " .. platform(),
    ("Layout: tabs=%d, windows=%d"):format(#api.nvim_list_tabpages(), #api.nvim_list_wins()),
    ("Defaults: swapfile=%s, undofile=%s, updatecount=%d, updatetime=%d"):format(
      yes(vim.go.swapfile),
      yes(vim.go.undofile),
      vim.o.updatecount,
      vim.o.updatetime
    ),
  }
  local function line(label, collect)
    -- Never include the exception or fall back to the detailed collector.
    local ok, result = pcall(collect)
    out[#out + 1] = label .. ": " .. (ok and result or "unavailable")
  end
  line("Buffers", buffers)
  line("Active LSP clients", clients)
  line("Diagnostics", diagnostics)
  line("Selected plugin modules loaded", modules)
  line("Executables found", available)
  return table.concat(out, "\n") .. "\n"
end
