local function press(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "mx", false)
end

describe("diagnostic error jumps", function()
  it("only opens a deferred diagnostic float for the original buffer in focus", function()
    local on_jump = vim.diagnostic.config().jump.on_jump
    local original = vim.api.nvim_get_current_buf()
    local other = vim.api.nvim_create_buf(true, false)
    local open, calls = vim.diagnostic.open_float, {}
    vim.diagnostic.open_float = function(opts)
      calls[#calls + 1] = opts.bufnr
    end
    local ok, err = pcall(function()
      local diagnostic = { bufnr = original, lnum = 0, col = 0, message = "first" }
      on_jump(diagnostic, original)
      vim.api.nvim_set_current_buf(other)
      on_jump(diagnostic, original) -- focus moved to another window
      on_jump(diagnostic, other) -- the jump window now displays another file
    end)
    vim.diagnostic.open_float = open
    vim.api.nvim_set_current_buf(original)
    vim.api.nvim_buf_delete(other, { force = true })
    assert.is_true(ok, tostring(err))
    assert.same({ original }, calls)
  end)

  it("skips other severities in both directions and respects counts", function()
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_buf_set_lines(
      buf,
      0,
      -1,
      false,
      { "start", "warn", "error", "hint", "error", "error" }
    )
    local diagnostics = {}
    for line, severity in ipairs({ "WARN", "ERROR", "HINT", "ERROR", "ERROR" }) do
      table.insert(
        diagnostics,
        { lnum = line, col = 0, severity = vim.diagnostic.severity[severity], message = severity }
      )
    end
    vim.diagnostic.set(vim.api.nvim_create_namespace("test:error-jumps"), buf, diagnostics)
    press("]e")
    assert.equals(3, vim.fn.line("."))
    press("2]e")
    assert.equals(6, vim.fn.line("."))
    press("[e")
    assert.equals(5, vim.fn.line("."))
    vim.api.nvim_buf_delete(buf, { force = true })
  end)
end)

describe("terminal selection", function()
  local terms, select
  before_each(function()
    terms, select = {}, vim.ui.select
  end)
  after_each(function()
    vim.ui.select = select
    for _, term in ipairs(terms) do
      term:shutdown()
    end
  end)
  it("accepts a terminal ID beyond the last line on the first command", function()
    assert.is_nil(package.loaded.toggleterm)
    assert.equals(1, vim.api.nvim_buf_line_count(0))
    vim.cmd([[3ToggleTerm direction=horizontal name="build shell"]])
    local term = require("toggleterm.terminal").get(3)
    terms[1] = term
    assert.equals("build shell", term.display_name)
    assert.equals("horizontal", term.direction)
    local job = term.job_id
    term:close()
    vim.cmd("3TermFocus")
    assert.is_true(term:is_focused())
    assert.equals(job, term.job_id)
    term:write("exit")
    assert.is_true(vim.wait(3000, function()
      return term.exit_code ~= nil
    end))
  end)
  it("opens on demand, omits hidden helpers and reuses the chosen terminal", function()
    assert.equals(2, vim.fn.exists(":TermSelect"))
    vim.cmd.TermSelect()
    local Terminal = require("toggleterm.terminal").Terminal
    for _, name in ipairs({ "build", "watch", "helper" }) do
      local term =
        Terminal:new({ display_name = name, hidden = name == "helper", direction = "horizontal" })
      table.insert(terms, term)
      term:open()
      term:close()
    end
    local displayed
    vim.ui.select = function(items, opts, choose)
      displayed = vim.tbl_map(opts.format_item, items)
      choose(items[2], 2)
    end
    press("<leader>ts")
    assert.equals(2, #displayed)
    assert.matches("watch", displayed[2])
    assert.equals(terms[2].bufnr, vim.api.nvim_get_current_buf())
    local win = vim.api.nvim_get_current_win()
    vim.cmd.wincmd("p")
    vim.cmd.TermSelect()
    assert.equals(win, vim.api.nvim_get_current_win())
  end)
end)

describe("one-shot find including ignored files", function()
  local dir
  local settings = require("config.settings")
  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir .. "/.git", "p")
    vim.fn.mkdir(dir .. "/build", "p")
    vim.fn.mkdir(dir .. "/excluded", "p")
    vim.fn.writefile({ "build/" }, dir .. "/.gitignore")
    for _, path in ipairs({ "visible.c", ".hidden", "build/result", "excluded/result" }) do
      vim.fn.writefile({}, dir .. "/" .. path)
    end
    settings.configure({
      search = { find_root = dir, hidden = false, exclude_dirs = { "excluded" } },
    })
  end)
  after_each(function()
    if vim.bo.filetype == "TelescopePrompt" then
      require("telescope.actions").close(vim.api.nvim_get_current_buf())
    end
    settings.reset()
    vim.fn.delete(dir, "rf")
  end)
  local function results(key, expected)
    press(key)
    local prompt = vim.api.nvim_get_current_buf()
    local picker = require("telescope.actions.state").get_current_picker(prompt)
    local finished = false
    picker:register_completion_callback(function()
      finished = true
    end)
    assert.is_true(vim.wait(3000, function()
      return finished
    end, 10))
    local paths = {}
    for entry in picker.manager:iter() do
      paths[#paths + 1] = entry.value:gsub("\\", "/"):gsub("^%./", "")
    end
    table.sort(paths)
    assert.same(expected, paths)
    require("telescope.actions").close(prompt)
  end
  it("includes ignored build products only for the requested invocation", function()
    results("<leader>ff", { "visible.c" })
    results("<leader>fa", { "build/result", "visible.c" })
    results("<leader>ff", { "visible.c" })
  end)
end)
