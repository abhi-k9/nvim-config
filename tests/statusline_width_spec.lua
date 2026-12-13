describe("global statusline width", function()
  local api = vim.api
  local dir, buf, columns, ns

  before_each(function()
    columns = vim.o.columns
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir .. "/src", "p")
    local git =
      vim.system({ "git", "init", "-q", "-b", "feature/long-branch-for-a-crowded-bar", dir }):wait()
    assert.equals(0, git.code, git.stderr)
    local path = dir .. "/src/sample.lua"
    vim.fn.writefile({ "local value = 0", "return value" }, path)
    api.nvim_cmd({ cmd = "edit", args = { path } }, {})
    buf = api.nvim_get_current_buf()
    require("lazy").load({ plugins = { "lualine.nvim" } })
    api.nvim_buf_set_lines(buf, 0, 1, false, { "local value = 1" })
    vim.b.gitsigns_status_dict = { added = 12, changed = 23, removed = 34 }
    ns = api.nvim_create_namespace("statusline_width_spec")
    local items = {}
    for severity = 1, 4 do
      items[severity] = { lnum = 0, col = 0, severity = severity, message = "test" }
    end
    vim.diagnostic.set(ns, buf, items)
  end)

  after_each(function()
    vim.o.columns = columns
    vim.diagnostic.reset(ns, buf)
    api.nvim_buf_delete(buf, { force = true })
    vim.fn.delete(dir, "rf")
  end)

  local function render(width)
    vim.o.columns = width
    local format = require("lualine").statusline(true)
    return api.nvim_eval_statusline(format, { maxwidth = width }).str
  end

  it("does not load Trouble just to render a matching filetype", function()
    local scratch = api.nvim_create_buf(false, true)
    api.nvim_set_current_buf(scratch)
    vim.bo.filetype = "trouble"
    assert.is_nil(package.loaded.trouble)
    render(100)
    api.nvim_buf_delete(scratch, { force = true })
    assert.is_nil(package.loaded.trouble)
  end)

  it("lets a crowded bar truncate Git details before the filename and file flags", function()
    vim.bo[buf].readonly = true
    vim.b.gitsigns_status_dict = { added = 1234, changed = 2345, removed = 3456 }
    for _, width in ipairs({ 40, 56, 79, 80, 81, 99, 100, 120 }) do
      local line = render(width)
      assert.is_truthy(line:find("sample.lua [+][-]", 1, true), line)
    end
  end)

  it("keeps a long Unicode directory valid when its bytes exceed the editor width", function()
    local parent = "表" .. string.rep("é", 90)
    api.nvim_buf_set_name(buf, dir .. "/" .. parent .. "/資料.lua")
    local line = render(180)
    assert.is_truthy(line:find("資料.lua [+]", 1, true), line)
    assert.is_truthy(line:find("éééé", 1, true), line)
  end)

  it("keeps the filename and modified flag visible and restores details after widening", function()
    for _, width in ipairs({ 56, 36 }) do
      local line = render(width)
      assert.is_truthy(line:find("sample.lua [+]", 1, true), line)
    end
    local line = render(300)
    assert.is_truthy(line:find("src[/\\]sample%.lua %[%+%]"), line)
    assert.is_truthy(line:find("utf-8", 1, true), line)
    assert.is_truthy(line:find("feature/long-branch", 1, true), line)
    assert.is_truthy(line:find("23", 1, true), line)
  end)
end)
