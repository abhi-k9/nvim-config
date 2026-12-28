-- :normal and feedkeys(..., "x") flush typeahead immediately. A child editor
-- lets Neovim's actual input loop resolve ambiguous mappings on its own clock.
local rpc = dofile("tests/fixtures/embedded.lua")
describe("Git review keyboard input", function()
  local editor, repo, file, disk, index, env
  local function git(...)
    local result = vim.system({ "git", "-C", repo, ... }):wait(10000)
    assert.equals(0, result.code, result.stderr)
    return result.stdout
  end

  local function eval(code, ...)
    return rpc.eval(editor, code, ...)
  end
  local function keys(input)
    rpc.keys(editor, input)
  end
  local function eventually(code)
    return assert(rpc.wait_for(editor, code, 6000, 20), code)
  end
  local function unchanged()
    assert.equals(disk, vim.fn.readfile(file, "B"))
    assert.equals(index, git("ls-files", "--stage"))
  end

  before_each(function()
    env = {}
    for _, name in ipairs({ "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR" }) do
      env[name] = vim.env[name] or false
      vim.env[name] = nil
    end
    repo = vim.fn.tempname()
    file = repo .. "/merge.lua"
    vim.fn.mkdir(repo, "p")
    git("init", "-q", "-b", "main")
    git("config", "user.name", "Review")
    git("config", "user.email", "review@example.invalid")
    git("config", "commit.gpgsign", "false")
    git("config", "core.autocrlf", "false")
    local function revision(side)
      vim.fn.writefile({ "local sum = add(alpha, beta)", "-- keep", "-- " .. side, "-- end" }, file)
      git("add", "merge.lua")
      git("commit", "-qm", side)
    end
    revision("base")
    git("switch", "-qc", "topic")
    revision("theirs")
    git("switch", "-q", "main")
    revision("ours")
    local merge = vim
      .system({ "git", "-C", repo, "-c", "merge.conflictStyle=merge", "merge", "topic" })
      :wait(10000)
    assert.equals(1, merge.code, merge.stderr)
    index, disk = git("ls-files", "--stage"), vim.fn.readfile(file, "B")
    assert.equals(3, #vim.split(vim.trim(index), "\n"))
    editor = rpc.start({
      vim.v.progpath,
      "--embed",
      "--headless",
      "--noplugin",
      "-i",
      "NONE",
      "-u",
      "tests/child_init.lua",
    })
    eval(
      [[
      vim.o.lines, vim.o.columns = 48, 145
      -- Exercise a non-first buffer. The keymap API returns its actual id.
      vim.api.nvim_set_current_buf(vim.api.nvim_create_buf(true, false))
      vim.cmd.edit(...)
      api = vim.api
      source = api.nvim_get_current_tabpage()
      buf = api.nvim_get_current_buf()
      vim.treesitter.start(buf, "lua")
      assert(vim.treesitter.get_parser(buf):parse()[1])
      function content() return api.nvim_buf_get_lines(buf, 0, -1, false) end
      function position() api.nvim_win_set_cursor(0, { 1, 17 }) end
      function local_map(key, mode)
        return vim.fn.maparg("<leader>" .. key, mode or "n", false, true).buffer == 1
      end
      function popup(text)
        for _, win in ipairs(api.nvim_list_wins()) do
          if api.nvim_win_get_config(win).relative ~= "" then
            local lines = api.nvim_buf_get_lines(api.nvim_win_get_buf(win), 0, -1, false)
            if table.concat(lines, "\n"):find(text, 1, true) then return true end
          end
        end
        return false
      end
      position()
    ]],
      file
    )
  end)

  after_each(function()
    rpc.stop(editor)
    editor = nil
    vim.fn.delete(repo, "rf")
    for name, value in pairs(env) do
      vim.env[name] = value or nil
    end
  end)

  local function open()
    keys("<Space>gd")
    -- Diffview can briefly restore panel focus as it finishes opening.
    -- Verify the selected window again on the next turn of the input loop.
    eventually([[
      if not vim.t.git_review or vim.fn.bufwinid(buf) < 0 then return false end
      if api.nvim_get_current_buf() ~= buf then
        api.nvim_set_current_win(vim.fn.bufwinid(buf))
        return false
      end
      return local_map("cso") and require("diffview.lib").get_current_view().initialized
    ]])
    eval("position()")
  end
  local function draft()
    eval([[api.nvim_buf_set_lines(buf, 0, -1, false, saved); position()]])
  end
  local function paused()
    local tick = eval("return vim.b[buf].changedtick")
    keys("<Space>cs")
    -- A menu can appear before timeoutlen when which-key already owns input.
    vim.wait(eval("return vim.o.timeoutlen") + 180, function()
      return false
    end)
    assert.equals(tick, eval("return vim.b[buf].changedtick"), "a partial chord edited the result")
    assert.is_true(eval("return vim.bo.modified and vim.deep_equal(saved, content())"))
    unchanged()
    eventually(
      [[return popup("Replace entire file with OURS") and popup("THEIRS") and popup("BASE")]]
    )
  end

  local function merge_draft()
    open()
    eval([[
      assert(not local_map("cs") and not local_map("cso", "x"))
      assert(vim.treesitter.get_parser(buf):parse()[1])
      api.nvim_buf_set_lines(buf, -1, -1, false, { "-- unsaved draft" })
      saved = content()
    ]])
    unchanged()
  end

  it("documents the plugin's marker choices outside the merge view", function()
    local guide = table.concat(require("config.keymap_picker").help_lines(), "\n")
    open()
    for _, key in ipairs({ "co", "ct", "cb", "ca", "cO", "cT", "cB", "cA", "dx", "dX" }) do
      local lhs = key:sub(1, 1) == "c" and "<leader>" .. key or key
      assert.equals(1, eval([[return vim.fn.maparg(..., "n", false, true).buffer]], lhs), lhs)
      assert.is_truthy(guide:find("[Guide]  " .. lhs .. "  ", 1, true), lhs)
    end
    unchanged()
  end)

  it("cancels a pending whole-file choice when the same buffer changes tabs", function()
    merge_draft()
    paused()
    local tick = eval("return vim.b[buf].changedtick")
    eval("api.nvim_set_current_tabpage(source); position()")
    keys("o")
    eventually([[return not popup("Replace entire file with OURS")]])
    -- Allow replay of an incorrectly queued prefix to reach its timeout.
    vim.wait(eval("return vim.o.timeoutlen") + 120, function()
      return false
    end)
    assert.equals(tick, eval("return vim.b[buf].changedtick"))
    assert.is_true(eval([[return vim.fn.mode() == "n" and not local_map("cso")
      and vim.bo.modified and vim.deep_equal(saved,content())]]))
    unchanged()
  end)

  it("does not replace an edit made while a side choice is pending", function()
    merge_draft()
    paused()
    eval([[api.nvim_buf_set_lines(buf,-1,-1,false,{"-- newer edit"}); saved=content()]])
    keys("t")
    eventually([[return not popup("Replace entire file with OURS")]])
    assert.is_true(eval("return vim.bo.modified and vim.deep_equal(saved, content())"))
    unchanged()
  end)

  it("protects a newer LOCAL draft when the choice started in a revision pane", function()
    merge_draft()
    eval([[
      local view = require("diffview.lib").get_current_view()
      api.nvim_set_current_win(view.cur_layout.a.id)
      assert(api.nvim_get_current_buf() ~= buf and local_map("cso"))
    ]])
    keys("<Space>cs")
    eventually([[return popup("Replace entire file with OURS")]])
    eval([[api.nvim_buf_set_lines(buf,-1,-1,false,{"-- newer LOCAL edit"}); saved=content()]])
    keys("o")
    eventually([[return not popup("Replace entire file with OURS")]])
    assert.is_true(eval("return vim.bo[buf].modified and vim.deep_equal(saved, content())"))
    unchanged()
  end)

  it("returns pre-existing local choices to the shared editing buffer", function()
    eval([[
      mine = function() vim.g.personal = true end
      vim.keymap.set("n", "<leader>cso", mine, {buf=buf,desc="Personal action"})
    ]])
    merge_draft()
    keys("g<C-x>")
    eventually([[return require("diffview.lib").get_current_view().cur_layout.name == "diff4_mixed"
      and api.nvim_get_current_buf() == buf and local_map("csb")]])
    keys("gt")
    eventually("return api.nvim_get_current_tabpage() == source")
    local personal = [[return vim.fn.maparg("<leader>cso","n",false,true).callback == mine]]
    assert.is_true(eval(personal))
    keys("gt")
    eventually([[return vim.t.git_review ~= nil and local_map("cso")
      and vim.fn.maparg("<leader>cso","n",false,true).callback ~= mine]])
    keys("<Space>gD")
    eventually("return api.nvim_get_current_tabpage() == source")
    assert.is_true(eval(personal))
    keys("<Space>cso")
    eventually("return vim.g.personal == true")
    assert.is_true(eval("return vim.bo.modified and vim.deep_equal(saved, content())"))
    unchanged()
  end)

  it("still accepts or cancels a delayed choice without which-key", function()
    merge_draft()
    eval([[
      package.loaded["which-key"] = nil
      package.preload["which-key"] = function() error("which-key unavailable") end
    ]])
    for _, key in ipairs({ "<Esc>", "o" }) do
      keys("<Space>cs")
      vim.wait(eval("return vim.o.timeoutlen") + 160, function()
        return false
      end)
      assert.is_true(eval("return vim.deep_equal(saved,content())"))
      keys(key)
      if key == "o" then
        eventually([[return #content() == 4 and vim.fn.mode() == "n"]])
        assert.equals(
          git("show", ":2:merge.lua"),
          eval([[return table.concat(content(), "\n") .. "\n"]])
        )
      else
        eventually([[return vim.fn.mode() == "n" and vim.deep_equal(saved, content())]])
      end
      unchanged()
    end
  end)

  it("loads real Visual line history on first use, then Normal whole-file history", function()
    assert.is_true(eval("return package.loaded.diffview == nil"))
    eval([[api.nvim_buf_set_lines(buf,-1,-1,false,{"-- unsaved draft"});saved=content()]])
    for _, request in ipairs({ { "2GVk<Space>gh", "1,2:merge.lua" }, { "<Space>gh", "" } }) do
      keys(request[1])
      eventually([[
        if not vim.t.git_review then return false end
        local panel = require("diffview.lib").get_current_view().panel
        return panel.entries and #panel.entries > 0
      ]])
      assert.equals(
        request[2],
        eval([[
        local opts = require("diffview.lib").get_current_view().panel.log_options.single_file
        return table.concat(opts.L or {}, ",")
      ]])
      )
      unchanged()
      keys("<Space>gD")
      eventually("return api.nvim_get_current_tabpage() == source")
      assert.is_true(eval("return vim.bo.modified and vim.deep_equal(saved, content())"))
      unchanged()
    end
  end)

  it("waits for explicit side choices and keeps the same file editable in another tab", function()
    keys("<Space>cs")
    eventually([[return vim.fn.getline(1) == "local sum = add(beta, alpha)"]])
    assert.is_true(eval("return package.loaded.diffview == nil"))
    unchanged()
    eval("api.nvim_win_set_cursor(0, { 1, 23 })")
    keys("<Space>cS")
    eventually([[return vim.fn.getline(1) == "local sum = add(alpha, beta)"]])
    unchanged()
    keys("2u")
    eventually([[return not vim.bo.modified]])
    merge_draft()
    paused()
    keys("<Esc>")
    eventually([[return not popup("Replace entire file with OURS") and vim.fn.mode() == "n"]])
    assert.is_true(eval("return vim.deep_equal(saved, content())"))
    unchanged()
    keys("<Space>c")
    eventually([[return popup("Replace entire result") and not popup("Swap parameter forward")]])
    keys("<Esc>")
    eventually([[return not popup("Replace entire result")]])
    keys("g<C-x>")
    eventually([[return require("diffview.lib").get_current_view().cur_layout.name == "diff4_mixed"
      and api.nvim_get_current_buf() == buf and local_map("csb")]])
    for _, help in ipairs({ "<F1>", "g?" }) do
      keys(help)
      eventually([[return popup("entire OURS") and popup("entire BASE") and popup("<leader>cso")]])
      keys("q")
      eventually([[return api.nvim_get_current_buf() == buf and not popup("entire OURS")]])
      assert.is_true(eval("return vim.deep_equal(saved, content())"))
      unchanged()
    end
    for _, choice in ipairs({ { "o", 2 }, { "t", 3 }, { "b", 1 } }) do
      local expected = git("show", ":" .. choice[2] .. ":merge.lua")
      for _, delay in ipairs({ false, true }) do
        draft()
        if delay then paused() end
        keys((delay and "" or "<Space>cs") .. choice[1])
        eventually([[return #content() == 4 and vim.fn.mode() == "n"]])
        assert.equals(expected, eval([[return table.concat(content(), "\n") .. "\n"]]))
        assert.is_true(eval("return vim.bo.modified"))
        unchanged()
      end
    end
    draft()
    keys("g<C-x>")
    eventually([[return require("diffview.lib").get_current_view().cur_layout.name == "diff1_plain"
      and api.nvim_get_current_buf() == buf and local_map("cso")]])
    paused()
    keys("<Esc>gt")
    eventually([[return api.nvim_get_current_tabpage() == source and not local_map("cso")]])
    eval("position()")
    keys("<Space>c")
    eventually([[return popup("Swap parameter forward") and not popup("Replace entire result")]])
    keys("s")
    eventually([[return vim.fn.getline(1) == "local sum = add(beta, alpha)"]])
    unchanged()
    draft()
    keys("gt")
    eventually([[return local_map("cso")]])
    keys("<Space>gD")
    eventually([[return api.nvim_get_current_tabpage() == source and not local_map("cso")]])
    assert.is_true(eval("return vim.bo.modified and vim.deep_equal(saved, content())"))
    unchanged()
    eval([[vim.keymap.set("n", "<leader>cs", "<Nop>", {buf=buf,desc="User action"})]])
    open()
    keys("<Space>gD")
    eventually([[return api.nvim_get_current_tabpage() == source and not local_map("cso")]])
    assert.equals("User action", eval([[return vim.fn.maparg("<leader>cs","n",false,true).desc]]))
    assert.is_true(eval("return vim.bo.modified and vim.deep_equal(saved, content())"))
    unchanged()
  end)
end)
