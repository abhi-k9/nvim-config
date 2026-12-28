describe("in-editor workflow references", function()
  local windows, select, notify, current, filetypes, group
  before_each(function()
    windows, filetypes = vim.api.nvim_list_wins(), 0
    current, select, notify = vim.api.nvim_get_current_win(), vim.ui.select, vim.notify
    group = vim.api.nvim_create_augroup("test_reference_filetypes", { clear = true })
    vim.api.nvim_create_autocmd("FileType", {
      group = group,
      callback = function()
        filetypes = filetypes + 1
      end,
    })
  end)
  after_each(function()
    vim.api.nvim_del_augroup_by_id(group)
    vim.ui.select = select
    vim.notify = notify
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if not vim.tbl_contains(windows, win) then vim.api.nvim_win_close(win, true) end
    end
    if vim.api.nvim_win_is_valid(current) then vim.api.nvim_set_current_win(current) end
  end)
  it(
    "reads the existing guide without editing its file or triggering filetype installers",
    function()
      local view = require("config.guides").show("quickstart")
      assert.same(
        vim.fn.readfile("docs/getting-started/quick-start.md"),
        vim.api.nvim_buf_get_lines(view.buf, 0, -1, false)
      )
      assert.is_false(vim.bo[view.buf].modifiable)
      assert.equals(0, filetypes)
      assert.is_truthy(
        vim.inspect(vim.api.nvim_win_get_config(view.win).footer):find("q / Esc", 1, true)
      )
      view.close()
      view.close()
      assert.is_true(vim.api.nvim_win_is_valid(current))
    end
  )
  it("completes documented plugin tags and opens their native help buffers", function()
    for tag, file in pairs({
      ["MiniAlign-modifiers-builtin"] = "mini-align.txt",
      ["mini.splitjoin"] = "mini-splitjoin.txt",
      ["blink-cmp.txt"] = "blink-cmp.txt",
      ["flash.nvim.txt"] = "flash.nvim.txt",
      ["neogen-usage"] = "neogen.txt",
      ["todo-comments.nvim.txt"] = "todo-comments.nvim.txt",
      ["ufo.txt"] = "ufo.txt",
      ["diffview.txt"] = "diffview.txt",
      ["diffview-commands"] = "diffview.txt",
      ["diffview-conflict-versions"] = "diffview.txt",
      ["gitsigns"] = "gitsigns.txt",
      ["dap-adapter"] = "dap.txt",
      ["dap-providers"] = "dap.txt",
      ["dap-terminal"] = "dap.txt",
      ["dap.repl.open()"] = "dap.txt",
      ["persistent-breakpoints"] = "persistent-breakpoints.txt",
    }) do
      assert.is_true(vim.tbl_contains(require("config.guides").complete(tag:sub(1, 3)), tag))
      vim.cmd.ConfigHelp(tag)
      assert.equals("help", vim.bo.buftype, tag)
      assert.equals(file, vim.fn.expand("%:t"))
      vim.cmd.helpclose()
    end
  end)
  it("opens the intended sections and provides native topic selection and completion", function()
    for name, heading in pairs({
      git = "# Review Git changes and resolve conflicts",
      manager = "## Migrate the plugin manager",
      launcher = "### Runtime path expansion",
      navigation = "## Find files, text and symbols",
      buffers = "## Keep a useful layout and resume work",
      workspace = "## Changing directories after startup",
      compile = "## Inspect compilation commands",
      profiles = "## Breakpoint profiles",
      breakpoints = "# Reliable breakpoint persistence",
    }) do
      vim.cmd.ConfigHelp(name)
      assert.equals(heading, vim.api.nvim_get_current_line(), name)
      local buf = vim.api.nvim_get_current_buf()
      vim.api.nvim_feedkeys("q", "mx", false)
      assert.equals(current, vim.api.nvim_get_current_win())
      assert.is_false(vim.api.nvim_buf_is_valid(buf))
    end
    assert.same({ "debugging" }, vim.fn.getcompletion("ConfigHelp deb", "cmdline"))
    local first_topic
    vim.ui.select = function(items, opts, callback)
      first_topic = opts.format_item(items[1])
      callback(nil)
    end
    vim.cmd.ConfigHelp()
    assert.equals("Everyday workflows", first_topic)
    assert.equals(current, vim.api.nvim_get_current_win())
  end)
  it("resolves every Markdown topic in the menu to its exact heading", function()
    local topics
    vim.ui.select = function(items, _, callback)
      topics = items
      callback(nil)
    end
    local guides = require("config.guides")
    guides.show()
    for _, topic in ipairs(topics) do
      local name, file, heading = topic[1], topic[3], topic[4]
      if file then
        local reader = assert(guides.show(name), name)
        local first = vim.fn.readfile("docs/" .. file, "", 1)[1]
        assert.equals(heading or first, vim.api.nvim_get_current_line(), name)
        reader.close()
      end
    end
  end)
  it("dismisses only the copy of a reference where q was pressed", function()
    local view = require("config.readonly").open({ "Report" })
    vim.cmd.wincmd("p")
    vim.cmd.split()
    local copy = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(copy, view.buf)
    vim.api.nvim_feedkeys("q", "mx", false)
    assert.is_false(vim.api.nvim_win_is_valid(copy))
    assert.is_true(vim.api.nvim_win_is_valid(view.win))
    view.close()
    assert.is_false(vim.api.nvim_buf_is_valid(view.buf))
  end)

  it("never closes a window that has been repurposed for another buffer", function()
    local view = require("config.readonly").open({ "Report" })
    local replacement = vim.api.nvim_create_buf(false, true)
    vim.bo[replacement].bufhidden = "wipe"
    vim.api.nvim_win_set_buf(view.win, replacement)
    view.close()
    assert.is_true(vim.api.nvim_win_is_valid(view.win))
    vim.api.nvim_win_close(view.win, true)
  end)
  it("keeps the close key and main actions visible in a narrow reader", function()
    local columns = vim.o.columns
    vim.o.columns = 32
    local guide = require("config.guides").show("git")
    local help = vim.api.nvim_win_get_config(guide.win)
    guide.close()
    local workspace = require("config.workspace").show()
    local report = vim.api.nvim_win_get_config(workspace.win)
    workspace.close()
    vim.o.columns = columns
    for _, config in ipairs({ help, report }) do
      local footer = config.footer[1][1]
      assert.is_true(vim.fn.strdisplaywidth(footer) <= config.width, footer)
      assert.matches("q", footer)
    end
    assert.matches("b topics.*gf link", help.footer[1][1])
    assert.matches("r refresh.*h guide", report.footer[1][1])
    assert.equals(current, vim.api.nvim_get_current_win())
  end)
  it("sizes short reports by wrapped screen rows up to the reader's height limit", function()
    local reader = require("config.readonly")
    local limit = math.max(1, math.floor((vim.o.lines - vim.o.cmdheight) * 0.8))
    for _, content in ipairs({ "Short", string.rep("界 ", 80), string.rep("wide ", 1000) }) do
      local view = reader.open({ content })
      local rows = vim.api.nvim_win_text_height(view.win, {}).all
      assert.equals(math.min(rows, limit), vim.api.nvim_win_get_height(view.win))
      view.close()
    end
  end)
  it("opens a direct guide if a selector integration fails", function()
    local warning
    vim.ui.select = function()
      error("selector unavailable")
    end
    vim.notify = function(message)
      warning = message
    end
    local view = require("config.guides").show()
    assert.same(
      vim.fn.readfile("docs/getting-started/quick-start.md"),
      vim.api.nvim_buf_get_lines(view.buf, 0, -1, false)
    )
    assert.is_truthy(warning:find(":ConfigHelp with Tab completion", 1, true))
  end)
  it("ignores a late selection after opening the fallback guide", function()
    local late
    vim.ui.select = function(items, _, callback)
      late = function()
        callback(items[2])
      end
      error("selector failed after queuing a choice")
    end
    local fallback = require("config.guides").show()
    late()
    assert.equals(fallback.win, vim.api.nvim_get_current_win())
  end)

  it("keeps both commands usable in a bare editor without optional plugins", function()
    local path = vim.fn.tempname() .. ".lua"
    vim.fn.writefile({
      ("vim.opt.rtp:prepend(%q)"):format(vim.fn.getcwd()),
      "require('config.commands')",
      "vim.cmd.WorkspaceInfo(); vim.api.nvim_win_close(0, true)",
      "vim.cmd.ConfigHelp('quickstart'); vim.api.nvim_win_close(0, true)",
      "assert(not package.loaded.dap and not package.loaded['neo-tree.command'] and not package.loaded.scoper)",
      "print('bare references passed')",
    }, path)
    local result = vim
      .system({ vim.v.progpath, "--headless", "--noplugin", "-u", "NONE", "-l", path }, { text = true })
      :wait(5000)
    vim.fn.delete(path)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, result.stderr)
    assert.is_truthy((result.stdout .. result.stderr):find("bare references passed", 1, true))
  end)
  it("inspects source-window directories in a bare editor across tabs", function()
    local result = vim
      .system({
        vim.v.progpath,
        "--headless",
        "--noplugin",
        "-u",
        "NONE",
        "-l",
        "tests/fixtures/window_context.lua",
      }, { text = true })
      :wait(5000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, result.stderr)
    assert.is_truthy(
      (result.stdout .. result.stderr):find(
        "Portable source-window context fixture passed",
        1,
        true
      )
    )
  end)
end)
