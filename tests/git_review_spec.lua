-- Real plugin, no network, no operations in the configuration repository.
local api = vim.api
local function keys(lhs)
  api.nvim_feedkeys(vim.keycode(lhs), "mx", false)
end

local function wait_for(check)
  assert.is_true(vim.wait(5000, check, 10), vim.inspect(vim.fn.getwininfo()))
end

local function view()
  return require("diffview.lib").get_current_view()
end

local function window(pattern)
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_buf_get_name(api.nvim_win_get_buf(win)):match(pattern) then return win end
  end
end

describe("Diffview+ Git reviews", function()
  local root, repo, before, source, columns, lines, env, notify

  local function git(...)
    local result = vim.system({ "git", "-C", repo, ... }, { text = true }):wait(10000)
    assert.equals(0, result.code, result.stderr)
    return vim.trim(result.stdout)
  end

  local function write(path, text)
    assert.equals(0, vim.fn.writefile({ text }, repo .. "/" .. path))
  end

  local function edit(path)
    api.nvim_cmd(
      { cmd = "edit", args = { repo .. "/" .. path }, magic = { file = false, bar = false } },
      {}
    )
  end

  before_each(function()
    notify = vim.notify
    env = {}
    for _, name in ipairs({ "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR" }) do
      env[name] = vim.env[name] or false
      vim.env[name] = nil
    end
    root = vim.fn.tempname()
    repo = root .. "/inner repo"
    vim.fn.mkdir(repo, "p")
    git("init", "-q", "-b", "main")
    git("config", "user.name", "Review")
    git("config", "user.email", "review@example.invalid")
    git("config", "commit.gpgsign", "false")
    git("config", "core.autocrlf", "false")
    write("a.txt", "base")
    write("b.txt", "other")
    git("add", ".")
    git("commit", "-qm", "base")
    before, columns, lines = api.nvim_get_current_tabpage(), vim.o.columns, vim.o.lines
    vim.cmd.tabnew()
    source = api.nvim_get_current_tabpage()
  end)

  after_each(function()
    vim.notify = notify
    for _, review in ipairs(vim.list_slice(require("diffview.lib").views)) do
      if review.tabpage and api.nvim_tabpage_is_valid(review.tabpage) then
        require("diffview").close(review.tabpage, { force = true })
      end
    end
    api.nvim_set_current_tabpage(before)
    if api.nvim_tabpage_is_valid(source) then
      vim.cmd("tabclose! " .. api.nvim_tabpage_get_number(source))
    end
    vim.o.columns, vim.o.lines = columns, lines
    for _, buf in ipairs(api.nvim_list_bufs()) do
      if api.nvim_buf_is_valid(buf) and vim.startswith(api.nvim_buf_get_name(buf), root) then
        api.nvim_buf_delete(buf, { force = true })
      end
    end
    -- Neovim removes its tempname tree on exit, after pending Gitsigns
    -- jobs have finished using these working directories.
    for name, value in pairs(env) do
      vim.env[name] = value or nil
    end
  end)

  it("returns to the exact split after moving a tab and refuses a dirty index pane", function()
    write("a.txt", "indexed")
    git("add", "a.txt")
    write("a.txt", "disk")
    edit("a.txt")
    vim.cmd.vsplit()
    local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
    api.nvim_buf_set_lines(buf, 0, -1, false, { "draft" })
    vim.o.columns, vim.o.lines = 78, 25
    keys("<leader>gd")
    wait_for(function()
      return window("/:0:/a.txt$") and view().panel:is_focused()
    end)
    assert.equals(1, #view().files.working)
    assert.equals(1, #view().files.staged)
    assert.is_true(api.nvim_win_get_height(0) <= 7)
    assert.equals("", vim.fn.maparg("<leader>b", "n"))
    assert.equals("Toggle review panel", vim.fn.maparg("<leader>gt", "n", false, true).desc)
    local stage = api.nvim_win_get_buf(window("/:0:/a.txt$"))
    assert.same({ "indexed" }, api.nvim_buf_get_lines(stage, 0, -1, false))
    api.nvim_buf_set_lines(stage, 0, -1, false, { "index draft" })
    local review = api.nvim_get_current_tabpage()
    local refusal
    vim.notify = function(text)
      refusal = text
    end
    keys("<leader>gd")
    vim.notify = notify
    assert.is_truthy(refusal:find("unsaved changes", 1, true))
    assert.equals(review, api.nvim_get_current_tabpage())
    assert.same({ "index draft" }, api.nvim_buf_get_lines(stage, 0, -1, false))
    api.nvim_buf_call(stage, function()
      vim.cmd.undo()
    end)
    vim.cmd.tabmove("0")
    keys("q")
    assert.equals(source, api.nvim_get_current_tabpage())
    assert.equals(win, api.nvim_get_current_win())
    assert.equals(buf, api.nvim_get_current_buf())
    assert.same({ "draft" }, api.nvim_buf_get_lines(buf, 0, -1, false))
    assert.is_true(vim.bo[buf].modified)
    assert.equals("indexed", git("show", ":a.txt"))
    assert.same({ "disk" }, vim.fn.readfile(repo .. "/a.txt"))
  end)

  it("keeps conflict markers and all three stages until an explicit decision", function()
    git("switch", "-qc", "topic")
    write("a.txt", "theirs")
    git("commit", "-qam", "incoming")
    git("switch", "-q", "main")
    write("a.txt", "ours")
    git("commit", "-qam", "ours")
    local merge =
      vim.system({ "git", "-C", repo, "-c", "merge.conflictStyle=merge", "merge", "topic" }):wait()
    assert.equals(1, merge.code)
    local index = git("ls-files", "-u")
    assert.equals(3, #vim.split(index, "\n"))
    edit("a.txt")
    local buf = api.nvim_get_current_buf()
    local markers = api.nvim_buf_get_lines(buf, 0, -1, false)
    keys("<leader>gd")
    wait_for(function()
      return window("/:3:/a.txt$") and window("/:2:/a.txt$")
    end)
    assert.equals("diff3_mixed", view().cur_layout.name)
    api.nvim_set_current_win(vim.fn.bufwinid(buf))
    api.nvim_win_set_cursor(0, { 2, 0 })
    keys("<leader>cb")
    keys("<leader>cB")
    assert.same(markers, api.nvim_buf_get_lines(buf, 0, -1, false))
    keys("g<C-x>")
    wait_for(function()
      return window("/:1:/a.txt$")
    end)
    assert.equals("diff4_mixed", view().cur_layout.name)
    api.nvim_set_current_win(vim.fn.bufwinid(buf))
    api.nvim_win_set_cursor(0, { 2, 0 })
    keys("<leader>co")
    assert.same({ "ours" }, api.nvim_buf_get_lines(buf, 0, -1, false))
    keys("<leader>gD")
    assert.is_true(vim.bo[buf].modified)
    assert.same(markers, vim.fn.readfile(repo .. "/a.txt"))
    assert.equals(index, git("ls-files", "-u"))
  end)
end)
