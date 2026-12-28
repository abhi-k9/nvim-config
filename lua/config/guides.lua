-- :ConfigHelp reads the same Markdown files as the repository. Keep the
-- topic name, menu label, path under docs/ and optional heading together.
-- The keymaps topic builds its content from live mappings and the index.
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
    "scrollbar",
    "Overview scrollbar and change markers",
    "configuration/editing-ui-configuration.md",
    "## Overview scrollbar",
  },
  {
    "workspace",
    "Directories, scopes and sessions",
    "configuration/search-session-configuration.md",
    "## Changing directories after startup",
  },
  {
    "debugging",
    "Launch configurations and debugging",
    "configuration/debug-terminal-configuration.md",
  },
  { "breakpoints", "Saved breakpoints and recovery", "workflows/breakpoint-persistence.md" },
  {
    "profiles",
    "Create and switch breakpoint profiles",
    "workflows/breakpoint-persistence.md",
    "## Breakpoint profiles",
  },
  {
    "formatting",
    "Formatting and save decisions (:FormatInfo)",
    "configuration/tooling-configuration.md",
    "## Inspect formatting for this file",
  },
  {
    "compile",
    "Inspect recorded compilation commands",
    "scoper/scoper-integration-notes.md",
    "## Inspect compilation commands",
  },
  { "git", "Git reviews and conflicts", "workflows/git-review.md" },
  { "keymaps", "Keymaps by mode and context" },
  { "search", "Search guide titles and headings" },
  { "recovery", "Recover unsaved work", "workflows/swap-files.md", "## Recover unsaved work" },
  { "swap", "Swap files and cleanup", "workflows/swap-files.md" },
  { "troubleshooting", "Troubleshooting and recovery", "workflows/troubleshooting.md" },
  { "help", "Help inside each feature", "getting-started/context-help.md" },
  {
    "diagnostics",
    "Choose :DiagnosticShare or :DiagnosticDump",
    "workflows/troubleshooting.md",
    "## Share diagnostics",
  },
  { "tools", "Missing tools and limited systems", "getting-started/limited-environments.md" },
  { "images", "Optional local-image previews", "configuration/image-previews.md" },
  {
    "manager",
    "Migrate and verify lazy.nvim",
    "workflows/install-update-uninstall.md",
    "## Migrate the plugin manager",
  },
  {
    "launcher",
    "Start a profile with special characters in its path",
    "workflows/install-update-uninstall.md",
    "### Runtime path expansion",
  },
  { "install", "Install, update and roll back", "workflows/install-update-uninstall.md" },
  {
    "offline",
    "Install from an offline seed",
    "workflows/offline-install.md",
    "## 2. Install (on the offline machine)",
  },
  { "migration", "Visual Studio migration", "getting-started/visual-studio-migration.md" },
  {
    "customization",
    "Local settings, :ConfigValidate and :ConfigInfo",
    "configuration/customization.md",
  },
}

-- Use the same tags as native help, but load only the requested provider.
-- The allowlist keeps documentation text out of executable Ex commands.
local help_plugins = {
  ["diffview.txt"] = "diffview-plus.nvim",
  ["diffview-commands"] = "diffview-plus.nvim",
  ["diffview-conflict-versions"] = "diffview-plus.nvim",
  ["gitsigns"] = "gitsigns.nvim",
  ["MiniAlign-modifiers-builtin"] = "mini.align",
  ["mini.splitjoin"] = "mini.splitjoin",
  ["flash.nvim.txt"] = "flash.nvim",
  ["neogen-usage"] = "neogen",
  ["todo-comments.nvim.txt"] = "todo-comments.nvim",
  ["blink-cmp.txt"] = "blink.cmp",
  ["ufo.txt"] = "nvim-ufo",
  ["dap-adapter"] = "nvim-dap",
  ["dap-providers"] = "nvim-dap",
  ["dap-terminal"] = "nvim-dap",
  ["dap.repl.open()"] = "nvim-dap",
  ["persistent-breakpoints"] = "persistent-breakpoints.nvim",
}

local help_tags = vim.tbl_keys(help_plugins)
table.sort(help_tags)

local function plugin_help(tag)
  local plugin = help_plugins[tag]
  if require("config.plugin_spec").find(plugin) then
    local ok, err = pcall(require("lazy").load, { plugins = { plugin } })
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

-- Resolve every read, including direct topics, search and history visits.
-- Compare real paths literally (vim.fs.relpath expands environment variables).
local docs = vim.fs.joinpath(root, "docs")
local function read_guide(file, base)
  if file:find("[:\\]") or file:sub(1, 1) == "/" or not file:match("%.md$") then return end
  base = base or vim.uv.fs_realpath(docs)
  if not base then return end
  local path = vim.uv.fs_realpath(vim.fs.joinpath(base, file))
  if not path or not path:match("%.md$") then return end
  local prefix = vim.fs.normalize(base, { plain = true }) .. "/"
  path = vim.fs.normalize(path, { plain = true })
  if not vim.startswith(path, prefix) then return end
  local stat = vim.uv.fs_stat(path)
  if not stat or stat.type ~= "file" then return end
  local ok, lines = pcall(vim.fn.readfile, path)
  if ok then return lines, path:sub(#prefix + 1) end
end

local function link_at_cursor(source)
  local text, col = vim.api.nvim_get_current_line(), vim.api.nvim_win_get_cursor(0)[2] + 1
  for first, target, last in text:gmatch("()%[[^%]]*%]%(([^%)]+)%)()") do
    if first <= col and col < last then
      local file, fragment = target:match("^([^#]*)#?(.*)$")
      if file:find("[:\\]") or file:sub(1, 1) == "/" then return end
      file = file == "" and source or vim.fs.dirname(source) .. "/" .. file
      return { "linked", vim.fs.basename(file), file, fragment = fragment }
    end
  end
end

-- Topics, fragments and outline results share the same rules for fenced examples.
local function headings(lines, visit)
  local fence, occurrences = nil, {}
  for index, text in ipairs(lines) do
    local marker = text:match("^%s*(```+)") or text:match("^%s*(~~~+)")
    if fence then
      if marker and vim.startswith(marker, fence) and vim.trim(text) == marker then fence = nil end
    elseif marker then
      fence = marker
    else
      local heading = text:match("^#+%s+(.+)")
      if heading then
        occurrences[text] = (occurrences[text] or 0) + 1
        if visit(index, heading, occurrences[text]) then return index end
      end
    end
  end
end

local function heading_line(lines, topic)
  local fragment = topic.fragment
  if not topic[4] and (not fragment or fragment == "") then return 1 end
  return headings(lines, function(index, heading, occurrence)
    if topic[4] then return lines[index] == topic[4] and occurrence == (topic.occurrence or 1) end
    local slug = vim.fn.tolower(vim.trim(heading)):gsub("%[([^%]]+)%]%([^%)]*%)", "%1")
    return slug:gsub("[^%w_ %-]", ""):gsub(" ", "-") == fragment
  end)
end

-- Keep destinations separate from displayed Markdown. Enter never parses
-- a search result as a command or filename. No picker plugin is required.
local function outline(query)
  local lines, targets = {}, {}
  local terms = vim.split(vim.fn.tolower(query or ""), "%s+", { trimempty = true })
  local function add(label, target)
    if #terms > 0 then
      local lower = vim.fn.tolower(label)
      for _, word in ipairs(terms) do
        if not lower:find(word, 1, true) then return end
      end
    end
    lines[#lines + 1], targets[#targets + 1] = label, target
  end
  for _, topic in ipairs(topics) do
    if topic[3] then add(topic[2] .. "  ·  " .. topic[1], topic) end
  end
  -- Resolve the root once for this search. Later visits resolve it again.
  local base = vim.uv.fs_realpath(docs)
  if base and vim.fn.isdirectory(base) == 1 then
    -- Include nested guides such as templates/cpp/README.md. Directory
    -- symlinks stay outside the walk and every file still passes read_guide.
    for file, kind in vim.fs.dir(base, { depth = math.huge }) do
      if kind == "file" and file:match("%.md$") then
        local content = read_guide(file, base)
        if content then
          local title = vim.fs.basename(file)
          headings(content, function(line, heading, occurrence)
            if line == 1 then title = heading end
            local label = line == 1 and heading or title .. "  ›  " .. heading
            -- The file can change between displaying the outline and pressing Enter.
            add(label, { "linked", title, file, content[line], occurrence = occurrence })
          end)
        end
      end
    end
  end
  if #lines == 0 then lines[1] = "No matching headings. Use b to choose another topic." end
  return lines, targets
end

local function page(topic)
  if topic[1] == "keymaps" then return require("config.keymap_picker").help_lines() end
  if topic[1] == "search" then return outline(topic.query) end
  local lines, file = read_guide(topic[3])
  if not lines then
    vim.notify(
      "Guide unavailable: " .. topic[3] .. ". Check the local docs folder.",
      vim.log.levels.WARN
    )
    return
  end
  local line = heading_line(lines, topic)
  if not line then
    local target = topic[4] or ("#" .. topic.fragment)
    vim.notify("Guide heading unavailable: " .. target, vim.log.levels.WARN)
    return
  end
  return lines, nil, file, line
end

-- A split shares the page's mappings. Each navigation builds a new trail
-- from that page without changing the history of a copy in another window.
local function open(initial)
  local function visit(destination, back, forward, close)
    local topic = destination.topic
    local lines, targets, file, line = page(topic)
    if not lines or (close and not close()) then return end
    local follow = targets and "Enter open" or file and "gf link"
    local reader = require("config.readonly").open(lines, {
      title = topic[2],
      filetype = "markdown",
      line = line,
      footer = follow
          and (" q / Esc: close | b topics | " .. follow .. " | ^O back | ^I forward | / search ")
        or " q / Esc: close | b: topics | /: search ",
      medium_footer = follow and " q close b topics " .. follow .. " ^O back ^I fwd ",
      short_footer = follow and " q b topics " .. follow .. " ^O ^I "
        or " q close b topics / search ",
      tiny_footer = targets and "q b Enter ^O ^I" or file and "q b gf ^O ^I" or "q b /",
      actions = {
        b = {
          desc = "Choose another guide",
          run = function()
            M.show()
          end,
        },
      },
    })
    if destination.view then vim.fn.winrestview(destination.view) end
    -- History holds only destinations and views, never windows or buffers.
    local function remember(rest)
      return { topic = topic, view = vim.fn.winsaveview(), rest = rest }
    end
    local function follow_target(target)
      if target then visit({ topic = target }, remember(back), nil, reader.close) end
    end
    local function bind(key, desc, fn)
      vim.keymap.set("n", key, fn, { buf = reader.buf, desc = desc })
    end
    if follow then
      bind("<C-o>", "Previous guide location", function()
        if back then visit(back, back.rest, remember(forward), reader.close) end
      end)
      bind("<C-i>", "Next guide location", function()
        if forward then visit(forward, remember(back), forward.rest, reader.close) end
      end)
    end
    if targets then
      local function choose_heading()
        follow_target(targets[vim.api.nvim_win_get_cursor(0)[1]])
      end
      bind("<CR>", "Open guide heading", choose_heading)
      bind("gf", "Open guide heading", choose_heading)
    elseif file then
      bind("gf", "Follow a local guide link", function()
        local target = link_at_cursor(file)
        if target then
          follow_target(target)
        else
          vim.notify("Place the cursor on a Markdown link inside docs/", vim.log.levels.INFO)
        end
      end)
    end
    return reader
  end
  return visit({ topic = initial })
end

local pending_selection

function M.show(name)
  pending_selection = nil -- a new command supersedes any outstanding picker
  if name and name ~= "" then
    local query = name:match("^search%s+(.+)$")
    if query then return open({ "search", "Guide search", query = query }) end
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
