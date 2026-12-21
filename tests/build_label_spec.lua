describe("Scoper build indicator", function()
  local api = vim.api
  local cwd, root, cols
  before_each(function()
    cols = vim.o.columns
    vim.o.columns = 150
    cwd = vim.fn.getcwd(-1, -1)
    root = vim.fn.tempname()
    for _, dir in ipairs({ "one/build", "one/out", "two/build", "empty" }) do
      vim.fn.mkdir(root .. "/" .. dir, "p")
      if dir ~= "empty" then
        vim.fn.writefile({ "[]" }, root .. "/" .. dir .. "/compile_commands.json")
      end
    end
  end)
  after_each(function()
    vim.cmd.cd(vim.fn.fnameescape(cwd))
    vim.o.columns = cols
    vim.fn.delete(root, "rf")
  end)
  it("follows manual and discovered selections across projects, leaving redraws cold", function()
    local label = require("config.build_label").setup(true)
    local function expect(text)
      assert(
        vim.wait(2000, function()
          return label() == text
        end, 10),
        label()
      )
    end
    vim.cmd.cd(vim.fn.fnameescape(root .. "/one"))
    expect("dir:build") -- Legacy boolean mode uses the first match.
    vim.cmd.ScoperDatabase("out")
    expect("dir:out")
    vim.cmd.ScoperDatabase("missing")
    expect("DB:!")
    vim.cmd.cd(vim.fn.fnameescape(root .. "/two"))
    expect("dir:build")
    vim.cmd.cd(vim.fn.fnameescape(root .. "/empty"))
    assert(vim.wait(1000, function()
      return require("scoper").snapshot().root:find("empty$") ~= nil
    end))
    expect("")
    assert.equals(1, #api.nvim_get_autocmds({
      group = "config_build_label",
      event = "User",
      pattern = "ScoperChanged",
    }))
  end)
end)
