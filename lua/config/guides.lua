-- Read the maintained guides directly; never execute text from a guide.
local M = {}
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local topics = {
  { "quickstart", "Everyday workflows", "getting-started/quick-start.md" },
  {
    "navigation",
    "Files, buffers and search",
    "getting-started/quick-start.md",
    "## Find files, text and symbols",
  },
  {
    "buffers",
    "Closing buffers and managing layouts",
    "getting-started/quick-start.md",
    "## Keep a useful layout and resume work",
  },
  {
    "workspace",
    "Directories, scopes and sessions",
    "configuration/search-session-configuration.md",
    "## Changing directories",
  },
  {
    "debugging",
    "Launch configurations and debugging",
    "configuration/debug-terminal-configuration.md",
  },
  { "git", "Git reviews and conflicts", "workflows/git-review.md" },
  { "keymaps", "Keymaps by mode and context" },
  { "help", "Help inside each feature", "getting-started/context-help.md" },
  { "tools", "Missing tools and limited systems", "getting-started/limited-environments.md" },
  { "images", "Optional local-image previews", "configuration/image-previews.md" },
  { "install", "Install, update and roll back", "workflows/install-update-uninstall.md" },
  {
    "offline",
    "Install from an offline seed",
    "workflows/offline-install.md",
    "## 2. Install (on the offline machine)",
  },
  { "migration", "Visual Studio migration", "getting-started/visual-studio-migration.md" },
  { "customization", "Local settings and project policy", "configuration/customization.md" },
}

-- Use the same tags as native help, but load only the requested provider.
-- The allowlist keeps documentation text out of executable Ex commands.
local help_plugins = {
  ["diffview.txt"] = "diffview-plus.nvim",
  ["diffview-commands"] = "diffview-plus.nvim",
  ["diffview-conflict-versions"] = "diffview-plus.nvim",
  ["gitsigns"] = "gitsigns.nvim",
  ["MiniAlign-modifiers-builtin"] = "mini.align",
  ["flash.nvim.txt"] = "flash.nvim",
  ["todo-comments.nvim.txt"] = "todo-comments.nvim",
  ["blink-cmp.txt"] = "blink.cmp",
  ["ufo.txt"] = "nvim-ufo",
  ["dap-adapter"] = "nvim-dap",
  ["dap-providers"] = "nvim-dap",
  ["dap-terminal"] = "nvim-dap",
  ["dap.repl.open()"] = "nvim-dap",
}

local help_tags = vim.tbl_keys(help_plugins)
table.sort(help_tags)

local function plugin_help(tag)
  local plugin = help_plugins[tag]
  -- The public list omits disabled plugins. Keep :help usable after a
  -- failed bootstrap without requiring the manager or a private module.
  local lazy = package.loaded.lazy
  if lazy and vim.iter(lazy.plugins()):any(function(spec)
    return spec.name == plugin
  end) then
    local ok, err = pcall(lazy.load, { plugins = { plugin } })
    if not ok then
      vim.notify("Could not load " .. plugin .. ": " .. tostring(err), vim.log.levels.WARN)
      return
    end
  end
  if not pcall(vim.cmd.help, tag) then
    vim.notify(
      "Help unavailable for " .. tag .. ". Check " .. plugin .. " in :Lazy.",
      vim.log.levels.WARN
    )
  end
end

function M.complete(prefix)
  local result = {}
  for _, topic in ipairs(topics) do
    if topic[1]:sub(1, #prefix) == prefix then result[#result + 1] = topic[1] end
  end
  for _, tag in ipairs(help_tags) do
    if vim.startswith(tag, prefix) then result[#result + 1] = tag end
  end
  return result
end

-- Scratch buffers have no filename for native gf to resolve against. Restrict
-- navigation to local Markdown inside docs, even through directory symlinks.
local function link_at_cursor(source)
  local text, col = vim.api.nvim_get_current_line(), vim.api.nvim_win_get_cursor(0)[2] + 1
  for first, target, last in text:gmatch("()%[[^%]]*%]%(([^%)]+)%)()") do
    if first <= col and col < last then
      local file, fragment = target:match("^([^#]*)#?(.*)$")
      if file == "" then return source, fragment end
      if file:find("[:\\]") or file:sub(1, 1) == "/" or not file:match("%.md$") then return end
      local docs = vim.uv.fs_realpath(vim.fs.joinpath(root, "docs"))
      if not docs then return end
      local path = vim.uv.fs_realpath(vim.fs.joinpath(docs, vim.fs.dirname(source), file))
      if path and path:match("%.md$") then return vim.fs.relpath(docs, path), fragment end
    end
  end
end

-- Match ATX headings used by the guides, ignoring examples in fenced blocks.
local function heading_line(lines, fragment)
  local fence
  for index, text in ipairs(lines) do
    local marker = text:match("^%s*(```)") or text:match("^%s*(~~~)")
    if marker and marker == fence then
      fence = nil
    elseif marker and not fence then
      fence = marker
    elseif not fence then
      local heading = text:match("^#+%s+(.+)")
      if heading then
        local slug = vim.fn.tolower(vim.trim(heading)):gsub("%[([^%]]+)%]%([^%)]*%)", "%1")
        slug = slug:gsub("[^%w_ %-]", ""):gsub(" ", "-")
        if slug == fragment then return index end
      end
    end
  end
end

local function open(topic, previous, fragment)
  local lines
  if topic[1] == "keymaps" then
    lines = require("config.keymap_picker").help_lines()
  else
    local path = vim.fs.joinpath(root, "docs", topic[3])
    local ok, contents = pcall(vim.fn.readfile, path)
    if not ok then
      vim.notify(
        "Guide unavailable: "
          .. path
          .. ". Restore the repository's docs folder; :help remains available.",
        vim.log.levels.WARN
      )
      return
    end
    lines = contents
  end
  local line = 1
  if topic[4] then
    for index, text in ipairs(lines) do
      if text:sub(1, #topic[4]) == topic[4] then
        line = index
        break
      end
    end
  end
  if fragment and fragment ~= "" then
    line = heading_line(lines, fragment)
    if not line then
      vim.notify("Guide heading unavailable: #" .. fragment, vim.log.levels.WARN)
      return
    end
  end
  -- Keep the source visible on a missing file or stale anchor.
  if previous then previous.close() end
  local reader = require("config.readonly").open(lines, {
    title = topic[2],
    filetype = "markdown",
    line = line,
    footer = topic[3] and " q / Esc: close | b: topics | gf: guide link | /: search "
      or " q / Esc: close | b: topics | /: search ",
    short_footer = topic[3] and " q close  b topics  gf link " or " q close b topics / search ",
    actions = {
      b = {
        desc = "Choose another guide",
        run = function()
          M.show()
        end,
      },
    },
  })
  if topic[3] then
    vim.keymap.set("n", "gf", function()
      local file, anchor = link_at_cursor(topic[3])
      if file then
        open({ "linked", vim.fs.basename(file), file }, reader, anchor)
      else
        vim.notify("Place the cursor on a Markdown link inside docs/", vim.log.levels.INFO)
      end
    end, { buf = reader.buf, desc = "Follow a local guide link" })
  end
  return reader
end

local pending_selection

function M.show(name)
  pending_selection = nil -- a new command supersedes any outstanding picker
  if name and name ~= "" then
    if help_plugins[name] then return plugin_help(name) end
    for _, topic in ipairs(topics) do
      if topic[1] == name then return open(topic) end
    end
    vim.notify(
      "Unknown guide: "
        .. name
        .. ". Use :ConfigHelp with Tab completion, or :ConfigHelp for the menu.",
      vim.log.levels.WARN
    )
    return
  end
  local function selected(topic)
    if pending_selection ~= selected then return end
    pending_selection = nil
    if topic then open(topic) end
  end
  pending_selection = selected
  local ok, err = pcall(vim.ui.select, topics, {
    prompt = "Configuration guides",
    format_item = function(topic)
      return topic[2]
    end,
  }, selected)
  if not ok then
    vim.notify(
      "Guide selector unavailable: "
        .. tostring(err)
        .. ". Use :ConfigHelp with Tab completion to choose a topic directly.",
      vim.log.levels.WARN
    )
    if pending_selection == selected then
      pending_selection = nil
      return open(topics[1])
    end
  end
end

return M
