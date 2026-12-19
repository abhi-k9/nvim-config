describe("resume Telescope grep", function()
  local keys, root, cwd, previous_scope, project_root
  local settings = require("config.settings")
  local function picker()
    return require("telescope.actions.state").get_current_picker(vim.api.nvim_get_current_buf())
  end
  local function close()
    if vim.bo.filetype == "TelescopePrompt" then
      require("telescope.actions").close(vim.api.nvim_get_current_buf())
    end
  end
  local function run(key)
    keys[key]()
    assert.equals("TelescopePrompt", vim.bo.filetype)
    return picker()
  end
  before_each(function()
    project_root = settings.project_root
    cwd, previous_scope = vim.fn.getcwd(), package.loaded.scoper
    root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/other", "p")
    vim.fn.writefile({ "needle one", "needle two", "needle three" }, root .. "/file.txt")
    vim.api.nvim_set_current_dir(root)
    keys = {}
    for _, key in ipairs(require("plugins.finder")[1].keys) do
      keys[key[1]] = key[2]
    end
  end)
  after_each(function()
    close()
    settings.project_root = project_root
    package.loaded.scoper = previous_scope
    vim.api.nvim_set_current_dir(cwd)
    -- Telescope can leave a hidden result buffer behind between cases.
    local result = vim.fn.bufnr(root .. "/file.txt")
    if result ~= -1 then vim.api.nvim_buf_delete(result, { force = true }) end
    vim.fn.delete(root, "rf")
  end)
  it("restores the query and selected match after jumping and using another picker", function()
    local first = run("<leader>fg")
    first:set_prompt("needle")
    assert(vim.wait(3000, function()
      return first.manager and first.manager:num_results() == 3
    end))
    first:set_selection(first:get_row(2))
    local selected = first:get_selection().lnum
    require("telescope.actions").select_default(first.prompt_bufnr)
    assert.equals(selected, vim.fn.line("."))
    run("<leader>ff")
    close()
    local alternate = run("<leader>fvg")
    alternate:set_prompt("three")
    assert(vim.wait(3000, function()
      return alternate.manager and alternate.manager:num_results() == 1
    end))
    close()
    local resumed = run("<leader>fl")
    assert(vim.wait(3000, function()
      return resumed:_get_prompt() == "needle"
        and resumed:get_selection()
        and resumed:get_selection().lnum == selected
    end))
  end)
  it(
    "resumes a word search, then starts fresh in a different project with the same grep root",
    function()
      vim.cmd.edit(vim.fn.fnameescape(root .. "/file.txt"))
      local first = run("<leader>fw")
      assert(vim.wait(3000, function()
        return first.manager and first.manager:num_results() == 3
      end))
      close()
      local resumed = run("<leader>fl")
      assert(vim.wait(3000, function()
        return resumed.manager and resumed.manager:num_results() == 3
      end))
      close()
      settings.project_root = function()
        return root .. "/other"
      end
      local fresh = run("<leader>fl")
      assert.equals("Live Grep", fresh.prompt_title)
      assert.equals("", fresh:_get_prompt())
      assert.equals(vim.fs.normalize(root), vim.fs.normalize(fresh.cwd))
    end
  )
  it("starts fresh when optional resume metadata is unavailable", function()
    local first = run("<leader>fg")
    first:set_prompt("needle")
    close()
    package.loaded.scoper = {
      snapshot = function()
        error("snapshot unavailable")
      end,
    }
    assert.equals("", run("<leader>fl"):_get_prompt())
    close()
    package.loaded.scoper = previous_scope
    settings.project_root = function()
      error("optional project metadata unavailable")
    end
    assert.equals("", run("<leader>fg"):_get_prompt())
    close()
    settings.project_root = project_root
    assert.equals("", run("<leader>fl"):_get_prompt())
  end)

  it("uses the resolved project grep directory for resume metadata", function()
    local get, calls = settings.get, 0
    settings.get = function(path, ...)
      if path == "search" then return { grep_root = "project" } end
      if path == "search.grep_root" then return "project" end
      return get(path, ...)
    end
    settings.project_root = function()
      calls = calls + 1
      return root
    end
    local ok, result = pcall(run, "<leader>fg")
    settings.get = get
    assert.is_true(ok, tostring(result))
    assert.equals(1, calls)
  end)

  it("opens an empty live grep on first use and after scope or directory changes", function()
    local scope = "first"
    package.loaded.scoper = {
      snapshot = function()
        return { scope = scope }
      end,
    }
    local first = run("<leader>fl")
    assert.equals("", first:_get_prompt())
    first:set_prompt("needle")
    close()
    scope = "second"
    local second = run("<leader>fl")
    assert.equals("", second:_get_prompt())
    second:set_prompt("another")
    close()
    vim.cmd.lcd(vim.fn.fnameescape(root .. "/other"))
    local third = run("<leader>fl")
    assert.equals("", third:_get_prompt())
    assert.equals(vim.fs.normalize(root .. "/other"), vim.fs.normalize(third.cwd))
  end)
end)
