local api = vim.api
local function press(key)
  api.nvim_feedkeys(vim.keycode(key), "mx", false)
end

describe("guide navigation and report layout", function()
  local win, columns, lines, select
  before_each(function()
    win, columns, lines, select =
      api.nvim_get_current_win(), vim.o.columns, vim.o.lines, vim.ui.select
  end)
  after_each(function()
    vim.ui.select = select
    while api.nvim_get_current_win() ~= win do
      api.nvim_win_close(0, true)
    end
    vim.o.columns, vim.o.lines = columns, lines
  end)

  local function view()
    vim.cmd.redraw()
    local saved = vim.fn.winsaveview()
    return { saved.lnum, saved.col, saved.topline, saved.skipcol }
  end

  it(
    "restores cursor and viewport both ways, and drops forward history after a new link",
    function()
      vim.cmd.ConfigHelp("quickstart")
      assert.is_true(vim.fn.search("swap-files.md") > 0)
      vim.cmd.normal({ "zz", bang = true })
      local start = view()
      assert.is_true(start[3] > 1)
      press("gf")
      assert.equals("## Recover unsaved work", api.nvim_get_current_line())
      vim.cmd.normal({ "5jzt", bang = true })
      local recovery = view()
      press("<C-o>")
      assert.same(start, view())
      press("<C-i>")
      assert.same(recovery, view())
      press("<C-o>")
      assert.is_true(vim.fn.search("Context help") > 0)
      press("gf")
      local here = api.nvim_get_current_buf()
      press("<C-i>")
      assert.equals(here, api.nvim_get_current_buf())
      press("q")
      assert.equals(win, api.nvim_get_current_win())
    end
  )

  it("keeps b for topics and completes the recovery shortcuts", function()
    for name, title in pairs({
      recovery = "## Recover unsaved work",
      swap = "# Swap files: collisions, recovery and cleanup",
      troubleshooting = "# Troubleshooting and recovery",
    }) do
      assert.is_true(vim.tbl_contains(vim.fn.getcompletion("ConfigHelp " .. name, "cmdline"), name))
      vim.cmd.ConfigHelp(name)
      assert.equals(title, api.nvim_get_current_line())
      press("q")
    end
    local shown
    vim.ui.select = function(_, opts, callback)
      shown = opts.prompt
      callback(nil)
    end
    vim.cmd.ConfigHelp("recovery")
    press("b")
    assert.equals("Configuration guides", shown)
    assert.equals(win, api.nvim_get_current_win())
  end)

  it("searches titles and headings by literal words and opens the selected result", function()
    vim.cmd("ConfigHelp search MAPPING active")
    assert.is_true(vim.fn.search("Which mapping is active", "wc") > 0)
    local list = view()
    press("<CR>")
    assert.equals("## Which mapping is active?", api.nvim_get_current_line())
    press("<C-o>")
    assert.same(list, view())
    press("q")
    vim.cmd("ConfigHelp search everyday workflows")
    press("<CR>")
    assert.equals("# Everyday workflows", api.nvim_get_current_line())
    press("q")
    vim.cmd("ConfigHelp search [no.*such")
    assert.matches("No matching", api.nvim_get_current_line())
    press("q")
    vim.cmd.ConfigHelp("search")
    assert.equals(0, vim.fn.search("Windows: quit every Neovim first", "wc"))
  end)

  it("opens nested template guides from the full outline", function()
    vim.cmd("ConfigHelp search project-root templates")
    assert.is_true(vim.fn.search("C++ project-root templates", "wc") > 0)
    press("<CR>")
    assert.equals("# C++ project-root templates", api.nvim_get_current_line())
    assert.is_false(vim.bo.modifiable)
  end)

  it("cannot follow an escaping symlink or turn documentation into an Ex command", function()
    if vim.fn.has("win32") == 1 then return end
    local link = vim.fn.stdpath("config") .. "/docs/test-outside.md"
    local outside = vim.fn.tempname() .. ".md"
    vim.fn.writefile({ "# Outside" }, outside)
    assert(vim.uv.fs_symlink(outside, link))
    vim.cmd.ConfigHelp("quickstart")
    local original = api.nvim_get_current_buf()
    for _, target in ipairs({
      "../test-outside.md",
      "x.md|let g:guide_injected=1",
      "file:///tmp/x.md",
      "../workflows/swap-files.md#bad",
    }) do
      vim.bo.modifiable = true
      api.nvim_buf_set_lines(0, 0, 1, false, { "[test](" .. target .. ")" })
      vim.bo.modifiable = false
      api.nvim_win_set_cursor(0, { 1, 0 })
      press("gf")
      press("<C-o>")
      assert.equals(original, api.nvim_get_current_buf())
      assert.is_nil(vim.g.guide_injected)
    end
    vim.fn.delete(link)
    vim.fn.delete(outside)
  end)

  it("resizes open guides and reports without changing focus or leaking listeners", function()
    local function count()
      return #api.nvim_get_autocmds({ event = "VimResized" })
    end
    local before = count()
    local guide = require("config.guides").show("git")
    local report = require("config.readonly").open({ string.rep("word ", 26) })
    for _, width in ipairs({ 24, 32, 40, 48, 110 }) do
      vim.o.columns = width
      api.nvim_exec_autocmds("VimResized", {})
      assert.equals(report.win, api.nvim_get_current_win())
      for _, reader in ipairs({ guide, report }) do
        local cfg = api.nvim_win_get_config(reader.win)
        assert.equals(math.min(100, math.floor(width * 0.9)), cfg.width)
        assert.equals(math.floor((width - cfg.width - 2) / 2), cfg.col)
        assert.equals(math.floor((vim.o.lines - cfg.height - 2) / 2), cfg.row)
        assert.is_true(vim.fn.strdisplaywidth(cfg.footer[1][1]) <= cfg.width)
      end
      local footer = api.nvim_win_get_config(guide.win).footer[1][1]
      assert.matches("q.*b.*gf.*%^O.*%^I", footer)
      assert.equals(
        api.nvim_win_text_height(report.win, {}).all,
        api.nvim_win_get_height(report.win)
      )
    end
    report.close()
    guide.close()
    assert.equals(before, count())
  end)
end)
