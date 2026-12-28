-- Invoke the registered keys so a stale Lazy stub or workspace-wide
-- diagnostics fallback cannot satisfy the assertions.
describe("alternate Telescope shortcuts", function()
  local settings = require("config.settings")
  local root, source, origin, prompt, ns, other, original, selected
  local api = vim.api

  before_each(function()
    root = vim.fn.tempname()
    for _, dir in ipairs({ "[ab]", "a" }) do
      vim.fn.mkdir(root .. "/" .. dir .. "/node_modules", "p")
      vim.fn.mkdir(root .. "/" .. dir .. "/.jj", "p")
      for _, path in ipairs({ "node_modules/live.txt", ".jj/excluded.txt" }) do
        vim.fn.writefile({ "needle " .. dir }, root .. "/" .. dir .. "/" .. path)
      end
    end
    settings.configure({ search = { root = root .. "/[ab]" } })
    origin, original = api.nvim_get_current_win(), api.nvim_get_current_buf()
    source = api.nvim_create_buf(true, false)
    api.nvim_buf_set_lines(source, 0, -1, false, { "needle" })
    api.nvim_win_set_buf(origin, source)
    ns = api.nvim_create_namespace("picker_fixture")
  end)

  local function close()
    if prompt and api.nvim_buf_is_valid(prompt) then require("telescope.actions").close(prompt) end
    prompt = nil
  end

  after_each(function()
    close()
    settings.reset()
    vim.diagnostic.reset(ns)
    api.nvim_win_set_buf(origin, original)
    for _, buf in pairs({ source, other, selected }) do
      if buf ~= original and api.nvim_buf_is_valid(buf) then
        api.nvim_buf_delete(buf, { force = true })
      end
    end
    other, selected = nil, nil
    vim.fn.delete(root, "rf")
  end)

  local function open(keys, query)
    vim.cmd.normal(vim.g.mapleader .. keys)
    assert.equals("TelescopePrompt", vim.bo.filetype)
    prompt = api.nvim_get_current_buf()
    local picker = require("telescope.actions.state").get_current_picker(prompt)
    local completed
    picker:register_completion_callback(function()
      completed = picker.manager
    end)
    -- The live prompt can already contain the next query when Telescope
    -- delivers the initial completion. Finish it before changing the text.
    local initial
    assert.is_true(vim.wait(4000, function()
      if not completed or completed ~= picker.manager then return false end
      if not query then return true end
      if not initial then
        initial = completed
        picker:set_prompt(query)
        return false
      end
      return completed ~= initial and picker:_get_prompt() == query
    end, 10))
    return picker
  end

  it("leaves the old prefix free and keeps the existing finder shortcuts", function()
    for key in ("fgwbrhkds"):gmatch(".") do
      assert.same({}, vim.fn.maparg("<leader>F" .. key, "n", false, true))
      assert.is_string(vim.fn.maparg("<leader>f" .. key, "n", false, true).desc)
    end
    assert.equals("Git status", vim.fn.maparg("<leader>fG", "n", false, true).desc)
  end)

  it("keeps literal roots and the alternate visibility policy for files and grep", function()
    for _, keys in ipairs({ "fvf", "fvg", "fvw" }) do
      local picker = open(keys, keys == "fvg" and "needle" or nil)
      assert.equals(1, picker.manager:num_results(), keys)
      local entry = picker.manager:get_entry(1)
      local filename = (entry.filename or entry.value):gsub("\\", "/")
      assert.equals("node_modules/live.txt", filename)
      if keys ~= "fvf" then assert.equals("needle [ab]", entry.text) end
      close()
      assert.equals(origin, api.nvim_get_current_win())
      assert.equals(source, api.nvim_get_current_buf())
    end
  end)

  it("resolves legacy overrides on every invocation and opens the exact file", function()
    settings.configure({
      search = { root = root .. "/[ab]", fzf = { exclude_dirs = { "node_modules" } } },
    })
    local picker = open("fvf")
    assert.equals(1, picker.manager:num_results())
    require("telescope.actions").select_default(prompt)
    selected = api.nvim_get_current_buf()
    assert.equals(origin, api.nvim_get_current_win())
    assert.equals(
      vim.fs.normalize(root .. "/[ab]/.jj/excluded.txt"),
      vim.fs.normalize(api.nvim_buf_get_name(0))
    )
    assert.equals("needle [ab]", vim.fn.getline(1))
    assert.same({ "needle" }, api.nvim_buf_get_lines(source, 0, -1, false))
  end)

  it("keeps listed files in both buffer pickers regardless of search exclusions", function()
    api.nvim_buf_set_name(source, root .. "/[ab]/node_modules/live.txt")
    for _, keys in ipairs({ "fb", "fB" }) do
      local picker = open(keys)
      local found = false
      for item in picker.manager:iter() do
        if item.bufnr == source then found = true end
      end
      assert.is_true(found, keys)
      close()
    end
  end)

  it("still prunes excluded directories during primary file and text search", function()
    vim.fn.writefile({ "needle" }, root .. "/[ab]/ordinary.txt")
    for _, keys in ipairs({ "ff", "fg" }) do
      local picker = open(keys, keys == "fg" and "needle" or nil)
      local found = false
      for item in picker.manager:iter() do
        local path = item.filename or item.value
        assert.is_nil(path:find("node_modules", 1, true))
        if path:find("ordinary.txt", 1, true) then found = true end
      end
      assert.is_true(found, keys)
      close()
    end
  end)

  it("restricts fD to the current buffer while fd includes other buffers", function()
    local function issue(buf, message)
      vim.diagnostic.set(
        ns,
        buf,
        { { lnum = 0, col = 0, message = message, severity = vim.diagnostic.severity.ERROR } }
      )
    end
    other = api.nvim_create_buf(true, false)
    api.nvim_buf_set_name(source, root .. "/[ab]/node_modules/live.txt")
    issue(source, "local problem")
    issue(other, "elsewhere")
    local current = open("fD")
    assert.equals(1, current.manager:num_results())
    assert.equals(source, current.manager:get_entry(1).value.bufnr)
    close()
    assert.equals(2, open("fd").manager:num_results())
    close()
  end)
end)
