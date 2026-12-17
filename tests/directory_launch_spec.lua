-- Exercise real startup, delayed Neo-tree callbacks and VimLeavePre in
-- separate editors. No user session directory or network provisioning.
describe("directory launch and resume", function()
  local root, editor

  local function eval(code)
    return vim.rpcrequest(editor, "nvim_exec_lua", code, {})
  end
  local function keys(text)
    vim.rpcrequest(editor, "nvim_input", text)
  end
  local function wait_for(code)
    assert.is_true(
      vim.wait(5000, function()
        return eval(code)
      end, 15),
      code
    )
  end
  local function start(skip_restore)
    editor = vim.fn.jobstart({
      vim.v.progpath,
      "--embed",
      "--headless",
      "--noplugin",
      "-n",
      "-i",
      "NONE",
      "-u",
      vim.fs.abspath("tests/minimal_init.lua"),
      "-c",
      [[lua vim.env.NVIM=nil; require("auto-session.config").root_dir = vim.fn.getcwd() .. "/sessions/"]]
        .. (skip_restore and "; require('auto-session.config').auto_restore=false" or ""),
      ".",
    }, { rpc = true, cwd = root, env = { NVIM_OFFLINE = "1" } })
    wait_for(
      [[return vim.v.vim_did_enter == 1 and #vim.fn.win_findbuf(vim.api.nvim_get_current_buf()) == 1
      and vim.bo.filetype ~= "neo-tree" and #vim.fn.getwininfo() == 2]]
    )
    -- Wait for the actual tree render, including its scheduled focus changes.
    wait_for([[for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local b=vim.api.nvim_win_get_buf(win)
      if vim.bo[b].filetype=="neo-tree" and vim.fn.match(vim.api.nvim_buf_get_lines(b,0,-1,false),"two.txt")>=0 then return true end
    end
    return false]])
  end
  local function quit()
    vim.rpcnotify(editor, "nvim_command", "qall")
    assert.equals(0, vim.fn.jobwait({ editor }, 5000)[1])
    editor = nil
  end
  local function current()
    return eval([[return vim.fn.expand("%:t")]])
  end

  before_each(function()
    root = vim.fn.tempname() .. "/sample project"
    vim.fn.mkdir(root, "p")
    for _, file in ipairs({ "one.txt", "two.txt" }) do
      vim.fn.writefile({ file }, root .. "/" .. file)
    end
  end)

  after_each(function()
    if editor then
      vim.fn.jobstop(editor)
      vim.fn.jobwait({ editor }, 5000)
      editor = nil
    end
    vim.fn.delete(root, "rf")
  end)

  it("shows one browser and keeps the file selected from the tree", function()
    start()
    assert.equals("", eval("return vim.bo.filetype"))
    eval([[vim.cmd("Neotree focus")]])
    wait_for([[return vim.bo.filetype == "neo-tree" and vim.fn.search("two.txt") > 0]])
    keys("<CR>")
    wait_for([[return vim.fn.expand("%:t") == "two.txt"]])
    quit()
    start()
    assert.equals("two.txt", current())
  end)

  for _, file in ipairs({ "one.txt", "two.txt" }) do
    it("remembers " .. file .. " when the sidebar is the last window closed", function()
      start()
      eval([[vim.cmd("edit one.txt"); vim.cmd("edit two.txt")]])
      if file == "one.txt" then eval([[vim.cmd("buffer one.txt")]]) end
      eval("vim.cmd.quit()")
      assert.equals("neo-tree", eval("return vim.bo.filetype"))
      quit()
      start()
      assert.equals(file, current())
    end)
  end

  it("does not replace a saved session when only browsing the directory", function()
    start()
    eval([[vim.cmd("edit two.txt")]])
    quit()
    local path = assert(vim.fn.glob(root .. "/sessions/*.vim", false, true)[1])
    local contents = vim.fn.readfile(path, "b")
    start(true)
    assert.equals("", current())
    quit()
    assert.same(contents, vim.fn.readfile(path, "b"))
  end)

  it("recovers an old directory layout and preserves a Telescope selection", function()
    start()
    eval([[vim.cmd("edit one.txt"); vim.cmd("edit two.txt"); vim.cmd("edit .")]])
    -- A pre-upgrade layout can have both files hidden behind the directory.
    quit()
    local path = assert(vim.fn.glob(root .. "/sessions/*.vim", false, true)[1])
    local script = vim.fn.readfile(path)
    assert.is_true(vim.fn.match(script, "setlocal filetype=directory") >= 0)
    start()
    assert.is_truthy(current():match("%.txt$"))
    keys("<Space>fb")
    wait_for([[return vim.bo.filetype == "TelescopePrompt" and vim.fn.mode()=="i"]])
    eval(
      [[local picker=require("telescope.actions.state").get_current_picker(vim.api.nvim_get_current_buf())
      picker:register_completion_callback(function()
        if picker:_get_prompt()=="one.txt" then vim.g.ready=true end
      end)]]
    )
    keys("one.txt")
    wait_for("return vim.g.ready")
    wait_for([[local e = require("telescope.actions.state").get_selected_entry()
      return e and e.bufnr == vim.fn.bufnr("one.txt")]])
    keys("<CR>")
    wait_for([[return vim.fn.expand("%:t") == "one.txt"]])
    quit()
    start()
    assert.equals("one.txt", current())
  end)
end)
