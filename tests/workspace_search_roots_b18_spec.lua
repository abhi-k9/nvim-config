describe("ordinary search roots in WorkspaceInfo", function()
  local settings = require("config.settings")
  local search = require("config.search")
  local root, src, other, source_win, other_win, save_cwd, source_buf
  local function report()
    return vim.api.nvim_buf_get_lines(0, 0, -1, false)
  end
  local function has(line)
    assert.is_true(vim.tbl_contains(report(), line), "Missing report line: " .. line)
  end
  local function refresh_from_other_window()
    local refresh = vim.fn.maparg("r", "n", false, true).callback
    vim.api.nvim_set_current_win(other_win)
    refresh()
  end

  before_each(function()
    settings.reset()
    save_cwd = vim.fn.getcwd(-1, -1)
    root = vim.fs.normalize(vim.fn.tempname()) .. "/cpp"
    src, other = root .. "/src", root .. "/other"
    vim.fn.mkdir(src, "p")
    vim.fn.mkdir(other, "p")
    vim.fn.writefile({ "int main() {}" }, src .. "/main.cpp")
    vim.cmd.tabnew()
    vim.cmd.cd(root)
    vim.cmd.lcd(other)
    other_win = vim.api.nvim_get_current_win()
    vim.cmd.split()
    vim.cmd.edit(src .. "/main.cpp")
    source_buf = vim.api.nvim_get_current_buf()
    vim.cmd.lcd(src)
    source_win = vim.api.nvim_get_current_win()
  end)
  after_each(function()
    settings.reset()
    vim.cmd("tabclose!")
    vim.cmd.cd(save_cwd)
    if vim.api.nvim_buf_is_valid(source_buf) then
      vim.api.nvim_buf_delete(source_buf, { force = true })
    end
    vim.fn.delete(vim.fs.dirname(root), "rf")
  end)

  it("keeps file and cwd policies distinct on open and source-window refresh", function()
    settings.configure({
      search = { find_root = "project", grep_root = "file", replace_root = "cwd" },
    })
    local expected = { search.root("find"), search.root("grep"), search.root("replace") }
    assert.same({ root, src, src }, expected)
    vim.cmd.WorkspaceInfo()
    has("Ordinary search roots:")
    has("  Find (project): " .. expected[1])
    has("  Grep (file): " .. expected[2])
    has("  Replace (cwd): " .. expected[3])
    vim.api.nvim_win_call(source_win, function()
      vim.cmd.lcd(root)
    end)
    refresh_from_other_window()
    has("  Find (project): " .. root)
    has("  Grep (file): " .. src)
    has("  Replace (cwd): " .. root)
  end)
  it("shares one settings snapshot across actions and renews it on refresh", function()
    local snapshot, count = search.snapshot, 0
    search.snapshot = function()
      count = count + 1
      return snapshot()
    end
    local ok, err = pcall(function()
      vim.cmd.WorkspaceInfo()
      assert.equals(1, count)
      settings.configure({ search = { root = "project" } })
      refresh_from_other_window()
      assert.equals(2, count)
      has("  Find, Grep, Replace (project): " .. root)
    end)
    search.snapshot = snapshot
    assert(ok, err)
  end)

  it("groups inherited static policies and flags a refused Replace root", function()
    settings.configure({ search = { root = "project" } })
    assert.is_nil(search.replace_options())
    vim.cmd.WorkspaceInfo()
    has("  Find, Grep, Replace (project): " .. root)
    has("  Replace unavailable: change cwd to its root before opening grug-far.")
  end)
  it("leaves custom root callbacks unevaluated on open and refresh", function()
    local count = 0
    settings.configure({
      search = {
        root = function()
          count = count + 1
          return src
        end,
      },
    })
    vim.cmd.WorkspaceInfo()
    has("  Replace (callback): computed on invocation")
    refresh_from_other_window()
    has("  Find (callback): computed on invocation")
    has("  Grep (callback): computed on invocation")
    has("  Replace (callback): computed on invocation")
    assert.equals(0, count)
    assert.equals(src, search.root("replace"))
    assert.equals(1, count)
  end)
  it("requests reopening when the original window changes buffers", function()
    vim.cmd.WorkspaceInfo()
    vim.api.nvim_win_set_buf(source_win, vim.api.nvim_win_get_buf(other_win))
    refresh_from_other_window()
    assert.is_truthy(table.concat(report(), "\n"):find("Original window changed buffers", 1, true))
  end)
end)
