local api = vim.api
local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), "xt", false)
end

describe("indent and conditional text objects", function()
  local path, buf, reg
  before_each(function()
    reg = vim.fn.getreginfo("z")
    path = vim.fn.tempname() .. ".lua"
    vim.fn.writefile({
      "local function run()",
      "  if true then",
      "    for i = 1, 3 do",
      "      print(i)",
      "    end",
      "  end",
      "end",
    }, path)
    api.nvim_cmd({ cmd = "edit", args = { path } }, {})
    buf = api.nvim_get_current_buf()
  end)
  after_each(function()
    press("<Esc>")
    vim.fn.setreg("z", reg)
    api.nvim_buf_delete(buf, { force = true })
    vim.fn.delete(path)
  end)

  it("looks ahead to the next conditional from outside the block", function()
    vim.fn.setreg("z", "")
    press('gg0"zyai')
    assert.same({
      "if true then",
      "    for i = 1, 3 do",
      "      print(i)",
      "    end",
      "  end",
    }, vim.fn.getreg("z", 1, true))
  end)

  it("keeps conditional selections after indent guides load", function()
    press('4G"zyai')
    assert.is_truthy(vim.fn.getreg("z"):find("if true then", 1, true), vim.fn.getreg("z"))
    press("4Gvii")
    assert.equals(3, vim.fn.line("v"))
    assert.equals(5, vim.fn.line("."))
    press("<Esc>")
  end)

  it("keeps the objects distinct after setup repeats and without a parser", function()
    require("blink.indent").setup()
    press('4G"zyai')
    assert.is_truthy(vim.fn.getreg("z"):find("if true then", 1, true))
    vim.bo[buf].filetype = "text"
    press('4G"zyaI')
    assert.same({ "    for i = 1, 3 do", "      print(i)", "    end" }, vim.fn.getreg("z", 1, true))
    press("4GviI")
    assert.equals(4, vim.fn.line("v"))
    assert.equals(4, vim.fn.line("."))
    assert.equals("V", vim.fn.mode())
  end)

  it("selects the enclosing indentation block and accepts a parent count", function()
    press("4G2[i")
    assert.equals(2, vim.fn.line("."))
    press("4G2]i")
    assert.equals(6, vim.fn.line("."))
    press('4G"zyiI')
    assert.same({ "      print(i)" }, vim.fn.getreg("z", 1, true))
    press('4G"zy2iI')
    assert.same({ "    for i = 1, 3 do", "      print(i)", "    end" }, vim.fn.getreg("z", 1, true))
    press("4GVaI")
    assert.equals(3, vim.fn.line("v"))
    assert.equals(5, vim.fn.line("."))
    press("<Esc>")
  end)
end)
