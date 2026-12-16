-- Keep the most recent grep separate from Telescope's general history.
-- Resume it only if the project, scope, working directory and visibility
-- rules still match. Reusing results from another project would be misleading.
local last_grep
local function grep_context(opts, policy)
  local scoper = package.loaded.scoper
  local scope = scoper and scoper.snapshot()
  if scoper and type(scope) ~= "table" then return nil end
  return {
    project = policy == "project" and opts.cwd or require("config.settings").project_root(),
    cwd = opts.cwd,
    scope = scope and {
      root = scope.root,
      name = scope.scope,
      enabled = scope.enabled,
      revision = scope.revision,
    },
    hidden = opts.hidden,
    no_ignore = opts.no_ignore,
    follow = opts.follow,
    ignores = opts.file_ignore_patterns,
  }
end

local function resume_grep(context)
  if not last_grep or not vim.deep_equal(last_grep.context, context) then return false end
  local picker = last_grep.picker
  if not picker.cache_picker or not picker.cache_picker.is_cached then return false end

  local state = require("telescope.state")
  local history = state.get_global_key("cached_pickers") or {}
  local index
  for i, item in ipairs(history) do
    if item == picker then
      index = i
      break
    end
  end
  if not index then
    -- Another picker evicted this grep. Reinsert it temporarily so
    -- Telescope can resume it and enforce its usual cache limit on close.
    table.insert(history, picker)
    state.set_global_key("cached_pickers", history)
    index = #history
  end
  require("telescope.builtin").resume({ cache_index = index })
  return true
end

-- Return true when we resumed the old picker. Otherwise the caller opens
-- a new one. If we cannot identify its context, skip caching that search.
return function(opts, policy, resume)
  local ok, context = pcall(grep_context, opts, policy)
  if ok and context then
    if resume and resume_grep(context) then return true end
    opts.attach_mappings = function(prompt)
      last_grep = {
        context = context,
        picker = require("telescope.actions.state").get_current_picker(prompt),
      }
      return true
    end
  end
  last_grep = nil
  return false
end
