describe("global statusline width", function()
  local api = vim.api
  local dir, buf, columns, ns

  before_each(function()
    columns = vim.o.columns
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir .. "/src", "p")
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

  it("keeps the filename and modified flag visible and restores details after widening", function()
    for _, width in ipairs({ 56, 36 }) do
      local line = render(width)
      assert.is_truthy(line:find("sample.lua [+]", 1, true), line)
    end
    local line = render(180)
    assert.is_truthy(line:find("src[/\\]sample%.lua %[%+%]"), line)
    assert.is_truthy(line:find("utf-8", 1, true), line)
    assert.is_truthy(line:find("23", 1, true), line)
  end)
end)
