-- Real plugin, no network, no operations in the configuration repository.
local barrier = dofile("tests/fixtures/barrier.lua")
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
  local root, repo, before, source, columns, lines, env, notify, input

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
    notify, input = vim.notify, vim.ui.input
    env = {}
    for _, name in ipairs({
      "REVIEW_TEST",
      "GIT_DIR",
      "GIT_WORK_TREE",
      "GIT_INDEX_FILE",
      "GIT_COMMON_DIR",
    }) do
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
    vim.notify, vim.ui.input = notify, input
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

  local function spawn(phase)
    return vim.system({
      vim.v.progpath,
      "--headless",
      "-u",
      "NONE",
      "-i",
      "NONE",
      "-n",
      "-l",
      "tests/fixtures/git_review_session.lua",
      repo,
      phase,
    }, { text = true })
  end

  local function child(phase)
    local result = spawn(phase):wait(15000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, phase .. ": " .. result.stderr)
    if phase == "shutdown" or phase == "shutdown-ordinary" then
      assert.same({ "writer" }, vim.fn.readfile(repo .. "/.git/exit-writers"))
    end
  end

  for _, phase in ipairs({ "delete", "delete-file" }) do
    it(
      "preserves real review, extra and ShaDa bytes on failure and retries via " .. phase,
      function()
        write("a.txt", "working copy")
        child(phase)
      end
    )
  end

  it("reports review write failures after publication and allows a retry", function()
    write("a.txt", "working copy")
    child("review-error")
  end)

  it("reports a rejected review listener after publishing the layout", function()
    write("a.txt", "working copy")
    child("redirect")
  end)

  it("keeps a native mksession review after closing it and exiting without a rewrite", function()
    write("a.txt", "working copy")
    child("native")
    local file = repo .. "/.git/native.vim.diffview.json"
    assert.equals(1, vim.fn.filereadable(file), "exit removed the saved review")
    assert.equals(1, #vim.json.decode(vim.fn.readfile(file)[1]).views)
  end)

  it("publishes and restores a review without touching a legacy writer's temporary file", function()
    write("a.txt", "working copy")
    local tmp = repo .. "/.git/sessions/Review.vim.diffview.json.tmp"
    vim.fn.mkdir(vim.fs.dirname(tmp), "p")
    assert.equals(0, vim.fn.writefile({ "other writer" }, tmp, "b"))
    child("save")
    assert.same({ "other writer" }, vim.fn.readfile(tmp, "b"))
    child("restore")
  end)

  it("ignores a mismatched companion without deleting it on restore", function()
    write("a.txt", "working copy")
    child("save")
    local file = repo .. "/.git/sessions/Review.vim.diffview.json"
    local review = vim.fn.readfile(file, "b")
    child("ordinary")
    -- Reproduce a script-only replacement, leaving the old companion behind.
    assert.equals(0, vim.fn.writefile(review, file, "b"))
    child("read-replaced")
    assert.same(review, vim.fn.readfile(file, "b"))
    assert.is_string(vim.json.decode(review[1]).session_sha256)
  end)

  it("still restores a legacy v1 review without a session digest", function()
    write("a.txt", "working copy")
    child("save")
    local file = repo .. "/.git/sessions/Review.vim.diffview.json"
    local review = vim.json.decode(vim.fn.readfile(file)[1])
    assert.equals(1, review.version)
    review.session_sha256 = nil
    assert.equals(0, vim.fn.writefile({ vim.json.encode(review) }, file))
    child("restore")
  end)

  for _, suffix in ipairs({ "", "-shared" }) do
    local source_kind = suffix == "" and "separate" or "shared"
    it("restores one review and one " .. source_kind .. " editing tab in a fresh editor", function()
      write("a.txt", "working copy")
      child("save" .. suffix)
      child("restore" .. suffix)
      assert.same({ "working copy" }, vim.fn.readfile(repo .. "/a.txt"))
      assert.equals("base", git("show", ":a.txt"))
    end)
  end

  for _, phase in ipairs({ "autosave", "autosave-hidden", "shutdown" }) do
    it("restores a live review from " .. phase .. " in a fresh editor", function()
      write("a.txt", "working copy")
      child(phase)
      child("restore")
      assert.same({ "working copy" }, vim.fn.readfile(repo .. "/a.txt"))
      assert.equals("base", git("show", ":a.txt"))
    end)
  end

  it("preserves a review through failed replacement and shutdown with its panels closed", function()
    write("a.txt", "working copy")
    child("save")
    local path = repo .. "/.git/sessions/Review.vim"
    local script = vim.fn.readfile(path, "b")
    local review = vim.fn.readfile(path .. ".diffview.json", "b")
    child("fail")
    assert.same(script, vim.fn.readfile(path, "b"))
    assert.same(review, vim.fn.readfile(path .. ".diffview.json", "b"))
    child("restore")
  end)

  for _, phase in ipairs({ "ordinary", "reuse", "shutdown-ordinary" }) do
    it(
      "does not resurrect a review after a fresh editor saves an ordinary layout via " .. phase,
      function()
        write("a.txt", "working copy")
        child("save")
        child(phase)
        child("read-ordinary")
      end
    )
  end

  if vim.fn.has("linux") == 1 then
    for _, mode in ipairs({ "review", "ordinary", "timeout", "draft" }) do
      local outcome = (mode == "timeout" or mode == "draft") and "skips restore" or "restores tabs"
      it(outcome .. " after a delayed ZR save (" .. mode .. ")", function()
        write("a.txt", "working copy")
        local init = vim.fn.fnamemodify("tests/fixtures/session_restart.lua", ":p")
        local result = vim
          .system({
            vim.v.progpath,
            "--headless",
            "-n",
            "-i",
            "NONE",
            "-u",
            init,
          }, {
            cwd = repo,
            env = { RESTART_MODE = mode },
            text = true,
          })
          :wait(20000)
        assert.equals(0, result.signal, result.stderr)
        assert.equals(0, result.code, result.stderr)
        local report = repo .. "/.git/restarted"
        assert.is_true(
          vim.wait(10000, function()
            return vim.fn.filereadable(report) == 1
          end),
          result.stderr
        )
        assert.same({ "passed" }, vim.fn.readfile(report))
        assert.same(
          { "writer", "SessionWritePre", "SessionWritePost" },
          vim.fn.readfile(repo .. "/.git/events")
        )
      end)
    end
  end

  local function overlap(older, newer)
    write("a.txt", "working copy")
    local job = spawn(older)
    local ok, err = xpcall(function()
      assert.equals("ready", barrier.await(job, repo .. "/.git/ready", 5000))
      child(newer)
    end, debug.traceback)
    write(".git/go", "go")
    local result = job:wait(10000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, older .. ": " .. result.stderr)
    assert.is_true(ok, tostring(err))
  end

  it("keeps an ordinary save made during the old review editor's VimLeavePre", function()
    overlap("hold-review", "ordinary")
    assert.is_nil(vim.uv.fs_stat(repo .. "/.git/sessions/Review.vim.diffview.json"))
    child("read-ordinary")
  end)

  it("keeps the newer review while an earlier post-write callback finishes", function()
    overlap("hold-ordinary", "save")
    child("restore")
  end)

  it("never attaches a delayed review to a replacement layout", function()
    overlap("hold-publishing-review", "ordinary")
    assert.is_nil(vim.uv.fs_stat(repo .. "/.git/sessions/Review.vim.diffview.json"))
    child("read-ordinary")
  end)

  it("never recreates a deleted review from a delayed writer", function()
    overlap("hold-publishing-review", "remove")
    local path = repo .. "/.git/sessions/Review.vim"
    assert.is_nil(vim.uv.fs_stat(path))
    assert.is_nil(vim.uv.fs_stat(path .. ".diffview.json"))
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
    -- The review borrows this LOCAL buffer from two editing windows.
    -- Its virtual lines should return with the unsaved text on close.
    local lens = { bufnr = buf }
    vim.lsp.codelens.enable(true, lens)
    local scrollopt = vim.o.scrollopt
    keys("<leader>gd")
    wait_for(function()
      return window("/:0:/a.txt$") and view().panel:is_focused()
    end)
    assert.is_false(vim.lsp.codelens.is_enabled(lens))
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
    assert.is_true(vim.lsp.codelens.is_enabled(lens))
    assert.equals(scrollopt, vim.o.scrollopt)
    assert.equals(buf, api.nvim_get_current_buf())
    assert.same({ "draft" }, api.nvim_buf_get_lines(buf, 0, -1, false))
    assert.is_true(vim.bo[buf].modified)
    assert.equals("indexed", git("show", ":a.txt"))
    assert.same({ "disk" }, vim.fn.readfile(repo .. "/a.txt"))
  end)

  local function open_conflict(style)
    git("switch", "-qc", "topic")
    write("a.txt", "theirs")
    git("commit", "-qam", "incoming")
    git("switch", "-q", "main")
    write("a.txt", "ours")
    git("commit", "-qam", "ours")
    local merge = vim
      .system({ "git", "-C", repo, "-c", "merge.conflictStyle=" .. style, "merge", "topic" })
      :wait()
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
    return buf, markers, index
  end

  it("defaults to keeping the file when THEIRS deleted it", function()
    git("switch", "-qc", "topic")
    git("rm", "-q", "a.txt")
    git("commit", "-qm", "delete")
    git("switch", "-q", "main")
    write("a.txt", "ours")
    git("commit", "-qam", "modify")
    assert.equals(1, vim.system({ "git", "-C", repo, "merge", "topic" }):wait().code)
    local index = git("ls-files", "--stage")
    edit("a.txt")
    local buf = api.nvim_get_current_buf()
    keys("<leader>gd")
    wait_for(function()
      return window("/:2:/a.txt$") and vim.fn.bufwinid(buf) > 0
    end)
    api.nvim_set_current_win(vim.fn.bufwinid(buf))
    local confirm, choice = vim.fn.confirm, nil
    vim.fn.confirm = function(_, buttons, default)
      choice = vim.split(buttons, "\n")[default]
      return default
    end
    local ok, err = pcall(keys, "<leader>cst")
    vim.fn.confirm = confirm
    assert.is_true(ok, err)
    assert.equals("&No", choice)
    assert.same({ "ours" }, api.nvim_buf_get_lines(buf, 0, -1, false))
    assert.same({ "ours" }, vim.fn.readfile(repo .. "/a.txt"))
    assert.equals(index, git("ls-files", "--stage"))
  end)

  it("chooses BASE for one or all conflicts with explicit ancestor markers", function()
    local buf, markers, index = open_conflict("diff3")
    -- Duplicate the real conflict in LOCAL to distinguish cb from cB.
    api.nvim_buf_set_lines(buf, -1, -1, false, markers)
    keys("<leader>cb")
    assert.same(vim.list_extend({ "base" }, markers), api.nvim_buf_get_lines(buf, 0, -1, false))
    keys("<leader>cB")
    assert.same({ "base", "base" }, api.nvim_buf_get_lines(buf, 0, -1, false))
    keys("<leader>gD")
    assert.same(markers, vim.fn.readfile(repo .. "/a.txt"))
    assert.equals(index, git("ls-files", "-u"))
  end)

  it("refuses BASE without ancestor markers and preserves all three stages", function()
    local buf, markers, index = open_conflict("merge")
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

  it(
    "keeps staged renames separate from the disk, deletions, binary and untracked files",
    function()
      git("mv", "b.txt", "renamed β.txt")
      write("a.txt", "staged")
      git("add", "a.txt")
      write("a.txt", "on disk")
      write("new.txt", "untracked")
      write("blob.bin", "a\nb") -- writefile encodes embedded newlines as NUL bytes.
      git("add", "blob.bin")
      vim.fn.delete(repo .. "/renamed β.txt")
      local index = git("ls-files", "--stage")
      edit("a.txt")
      keys("<leader>gi")
      wait_for(function()
        return view() and window("/:0:/a.txt$")
      end)
      local files = {}
      for _, file in view().files:iter() do
        files[file.path] = file.status
      end
      assert.same({ ["a.txt"] = "M", ["renamed β.txt"] = "R", ["blob.bin"] = "A" }, files)
      assert.same(
        { "staged" },
        api.nvim_buf_get_lines(api.nvim_win_get_buf(window("/:0:/a.txt$")), 0, -1, false)
      )
      keys("<Tab>")
      wait_for(function()
        return view().panel.cur_file.path == "blob.bin"
      end)
      keys("<S-Tab>")
      wait_for(function()
        return view().panel.cur_file.path == "a.txt"
      end)
      keys("Vjw")
      assert.equals(2, view().panel:count_selected())
      keys("H")
      assert.equals(1, #view().panel:ordered_file_list())
      keys("H")
      keys("C")
      assert.equals(0, view().panel:count_selected())
      keys("q")
      keys("<leader>gd")
      wait_for(function()
        return window("/:0:/a.txt$")
      end)
      local working = {}
      for _, file in ipairs(view().files.working) do
        working[file.path] = file.status
      end
      assert.same({ ["a.txt"] = "M", ["renamed β.txt"] = "D", ["new.txt"] = "?" }, working)
      keys("<leader>gd")
      assert.equals(index, git("ls-files", "--stage"))
    end
  )

  it(
    "compares a literal file and follows its history through a rename inside a nested checkout",
    function()
      git("init", "-q", root)
      local path = "new [ab] Ω.txt"
      git("mv", "a.txt", path)
      write("new a Ω.txt", "sibling")
      git("add", ".")
      git("commit", "-qm", "rename")
      write(path, "working")
      write("new a Ω.txt", "other change")
      local cwd = vim.fn.getcwd()
      edit(path)
      vim.ui.input = function(_, cb)
        cb("HEAD")
      end
      keys("<leader>gf")
      wait_for(function()
        return view() and window("/new %[ab%] Ω.txt$") and view().panel.cur_file
      end)
      assert.equals(repo, vim.fn.getcwd())
      assert.equals(cwd, vim.fn.getcwd(-1, -1))
      assert.equals(1, view().files:len())
      assert.equals(path, view().panel.cur_file.path)
      assert.equals(git("rev-parse", "HEAD"), view().left.commit)
      keys("<leader>gD")
      assert.equals(cwd, vim.fn.getcwd())
      keys("<leader>gh")
      wait_for(function()
        return view() and #view().panel.entries >= 2
      end)
      assert.equals(path, view().panel.entries[1].files[1].path)
      assert.equals("a.txt", view().panel.entries[2].files[1].path)
      keys("q")
      keys("<leader>gl")
      wait_for(function()
        return view() and view().pinned_path == path and window("/new %[ab%] Ω.txt$")
      end)
      keys("q")
      keys("<leader>gH")
      wait_for(function()
        return view() and #view().panel.entries >= 2
      end)
      assert.same({}, view().adapter.ctx.path_args)
      keys("q")
    end
  )

  it("uses the merge base of diverged branches and excludes uncommitted edits", function()
    local base = git("rev-parse", "HEAD")
    git("switch", "-qc", "base-branch")
    write("b.txt", "upstream")
    git("commit", "-qam", "upstream")
    git("switch", "-q", "main")
    write("a.txt", "topic")
    git("commit", "-qam", "topic")
    write("b.txt", "local")
    edit("a.txt")
    vim.ui.input = function(_, cb)
      cb("base-branch")
    end
    keys("<leader>gm")
    wait_for(function()
      return view() and view().panel.cur_file
    end)
    assert.equals(base, view().left.commit)
    assert.equals(git("rev-parse", "HEAD"), view().right.commit)
    assert.equals(1, view().files:len())
    assert.equals("a.txt", view().panel.cur_file.path)
    keys("<leader>gD")
    vim.cmd.DiffviewOpen("base-branch..HEAD")
    wait_for(function()
      return view() and view().panel.cur_file
    end)
    assert.equals(2, view().files:len())
    keys("<leader>gD")
  end)

  it("lets the overview check its configured Git even without Git on PATH", function()
    -- Probe the bare name as unavailable without changing PATH beneath
    -- Gitsigns' delayed DirChanged jobs. The absolute command still runs.
    vim.cmd.tcd(vim.fn.fnameescape(repo))
    local config = require("diffview.config").get_config()
    local cmd, executable, git_path = config.git_cmd, vim.fn.executable, vim.fn.exepath("git")
    local message
    vim.notify = function(text, level)
      if level == vim.log.levels.ERROR then message = text end
    end
    local ok, err = pcall(function()
      vim.fn.executable = function(name)
        if name == "git" then return 0 end
        return executable(name)
      end
      keys("<leader>gw")
      assert.matches("git_cmd", message or "")
      assert.equals(source, api.nvim_get_current_tabpage())
      config.git_cmd = { git_path, "-c", "color.ui=false" }
      keys("<leader>gw")
      assert.equals(repo, view().adapter.ctx.toplevel)
    end)
    vim.fn.executable, config.git_cmd = executable, cmd
    assert.is_true(ok, err)
  end)

  it("opens the selected worktree, scopes nested reviews and returns via the overview", function()
    local linked = root .. "/linked [ab]"
    git("worktree", "add", "-qb", "linked", linked)
    vim.fn.writefile({ "linked change" }, linked .. "/a.txt")
    git("-C", linked, "add", "a.txt")
    edit("a.txt")
    local cwd = vim.fn.getcwd()
    keys("<leader>gw")
    wait_for(function()
      return view() and #view().entries == 2 and vim.fn.line("$") >= 2
    end)
    local overview = api.nvim_get_current_win()
    keys("gg")
    if not api.nvim_get_current_line():find("linked", 1, true) then keys("j") end
    assert.is_truthy(api.nvim_get_current_line():find("linked", 1, true))
    keys("<CR>")
    wait_for(function()
      return vim.t.git_review.root == linked and window("/:0:/a.txt$")
    end)
    assert.equals(linked, vim.fn.getcwd())
    local working = api.nvim_get_current_tabpage()
    keys("<leader>gi")
    wait_for(function()
      return api.nvim_get_current_tabpage() ~= working and window("/:0:/a.txt$")
    end)
    assert.equals(linked, view().adapter.ctx.toplevel)
    keys("q")
    assert.equals(working, api.nvim_get_current_tabpage())
    keys("<leader>gD")
    assert.equals(overview, api.nvim_get_current_win())
    keys("q")
    assert.equals(source, api.nvim_get_current_tabpage())
    assert.equals(cwd, vim.fn.getcwd())
  end)

  it("uses the native file, directory and three-way commands outside Git", function()
    local left, right = root .. "/a", root .. "/b"
    vim.fn.mkdir(left, "p")
    vim.fn.mkdir(right, "p")
    vim.fn.writefile({ "left" }, left .. "/f")
    vim.fn.writefile({ "right" }, right .. "/f")
    vim.fn.writefile({ "draft" }, root .. "/output")
    vim.cmd.tcd(root)
    vim.cmd.DiffviewDiffFiles("a/f", "b/f")
    wait_for(function()
      return window("/a/f$") and window("/b/f$")
    end)
    keys("<leader>gD")
    vim.cmd.DiffviewDiffDirs("a", "b")
    wait_for(function()
      return view() and view().panel.cur_file
    end)
    assert.equals(1, view().files:len())
    keys("<leader>gD")
    vim.cmd.DiffviewMergeFiles("output", "a/f", "b/f")
    wait_for(function()
      return window("/output$") and view().cur_layout.name == "diff3_mixed"
    end)
    keys("<leader>gD")
    assert.same({ "draft" }, vim.fn.readfile(root .. "/output"))
  end)

  local function select_worktree(branch)
    keys("gg")
    assert.is_true(vim.fn.search(branch, "wc") > 0)
  end

  local function activate_worktree(lhs)
    if lhs == "<2-LeftMouse>" then
      vim.fn.maparg(lhs, "n", false, true).callback()
    else
      keys(lhs)
    end
  end

  it("opens literal worktree names without selecting an expanded sibling", function()
    local trees = {
      brackets = root .. "/tree [ab]",
      sibling = root .. "/tree a",
      variable = root .. "/$REVIEW_TEST",
      braces = root .. "/tree {a,b}",
    }
    local function snapshot(path)
      return { vim.fn.readfile(path .. "/a.txt", "B"), git("-C", path, "ls-files", "--stage") }
    end
    local snapshots = { [repo] = snapshot(repo) }
    for branch, path in pairs(trees) do
      git("worktree", "add", "-qb", branch, path)
      vim.fn.writefile({ branch }, path .. "/a.txt")
      snapshots[path] = snapshot(path)
    end
    edit("a.txt")
    local draft = api.nvim_get_current_buf()
    api.nvim_buf_set_lines(draft, 0, -1, false, { "unsaved original" })
    keys("<leader>gw")
    wait_for(function()
      return view() and #view().entries == 5 and vim.fn.line("$") == 5
    end)
    local overview = api.nvim_get_current_tabpage()
    for lhs, branch in pairs({
      ["<CR>"] = "brackets",
      o = "variable",
      l = "braces",
      ["<2-LeftMouse>"] = "sibling",
    }) do
      select_worktree(branch)
      activate_worktree(lhs)
      local path = trees[branch]
      local pattern = "^" .. vim.pesc(path) .. "/a%.txt$"
      wait_for(function()
        return window(pattern)
      end)
      assert.equals(path, view().adapter.ctx.toplevel)
      assert.equals(path, vim.fn.getcwd())
      local buf = api.nvim_win_get_buf(window(pattern))
      assert.same({ branch }, api.nvim_buf_get_lines(buf, 0, -1, false))
      keys("<leader>gD")
      assert.equals(overview, api.nvim_get_current_tabpage())
    end
    keys("q")
    assert.equals(source, api.nvim_get_current_tabpage())
    assert.same({ "unsaved original" }, api.nvim_buf_get_lines(draft, 0, -1, false))
    assert.is_true(vim.bo[draft].modified)
    for path, before_entry in pairs(snapshots) do
      assert.same(before_entry, snapshot(path))
    end
  end)

  it("refuses a root that :tcd would expand to a different worktree", function()
    local path = root .. "/$REVIEW_TEST"
    local sibling = root .. "/sibling"
    git("worktree", "add", "-qb", "variable", path)
    git("worktree", "add", "-qb", "sibling", sibling)
    git("worktree", "add", "-qb", "embedded", root .. "/tree-$REVIEW_TEST")
    vim.fn.writefile({ "variable" }, path .. "/a.txt")
    edit("a.txt")
    keys("<leader>gw")
    wait_for(function()
      return vim.fn.line("$") == 4
    end)
    local overview = api.nvim_get_current_tabpage()
    -- The variable can be set after the overview has already loaded.
    vim.env.REVIEW_TEST = "sibling"
    local warned
    vim.notify = function(message)
      warned = message
    end
    for _, branch in ipairs({ "variable", "embedded" }) do
      select_worktree(branch)
      warned = nil
      keys("<CR>")
      assert.equals(overview, api.nvim_get_current_tabpage())
      assert.is_truthy(warned and warned:find("environment variable", 1, true))
    end
    keys("q")
    api.nvim_cmd(
      { cmd = "edit", args = { path .. "/a.txt" }, magic = { file = false, bar = false } },
      {}
    )
    assert.equals("variable", vim.fn.getline(1))
    for _, lhs in ipairs({ "gd", "gh", "gl", "gH", "gi", "gm", "gf", "gw" }) do
      warned = nil
      keys("<leader>" .. lhs)
      assert.equals(source, api.nvim_get_current_tabpage())
      assert.is_truthy(warned and warned:find("Use Git directly", 1, true), lhs)
    end
  end)

  it("still refuses a POSIX backslash that resolves to another worktree", function()
    if vim.fn.has("win32") == 1 then return end
    local path = root .. "/tree\\child"
    git("worktree", "add", "-qb", "backslash", path)
    git("worktree", "add", "-qb", "sibling", root .. "/tree/child")
    edit("a.txt")
    keys("<leader>gw")
    wait_for(function()
      return vim.fn.line("$") == 3
    end)
    local overview = api.nvim_get_current_tabpage()
    -- Shift the row and ensure the guard follows the refreshed list.
    git("worktree", "add", "-qb", "earlier", root .. "/aaa")
    keys("R")
    wait_for(function()
      return vim.fn.line("$") == 4
    end)
    select_worktree("backslash")
    local warned
    vim.notify = function(message)
      warned = message
    end
    for _, lhs in ipairs({ "<CR>", "o", "l", "<2-LeftMouse>" }) do
      warned = nil
      activate_worktree(lhs)
      assert.equals(overview, api.nvim_get_current_tabpage())
      assert.is_truthy(warned and warned:find(path, 1, true), lhs)
    end
    keys("q")
  end)

  it("reports an empty history and a non-repository without opening a stray tab", function()
    write("untracked.txt", "draft")
    edit("untracked.txt")
    local messages = {}
    vim.notify = function(message)
      table.insert(messages, message)
    end
    keys("<leader>gh")
    assert.equals(source, api.nvim_get_current_tabpage())
    assert.is_truthy(table.concat(messages):find("No git history", 1, true))
    vim.cmd.tcd(root)
    vim.cmd.enew()
    keys("<leader>gi")
    assert.equals(source, api.nvim_get_current_tabpage())
    assert.is_truthy(table.concat(messages):find("Git worktree", 1, true))
  end)
end)
