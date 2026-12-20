describe("session saves preserve debugger UI visibility", function()
  local original_dap, original_ui, original_windows, spec, active, opened, closed, layouts

  before_each(function()
    original_dap = package.loaded.dap
    original_ui = package.loaded.dapui
    original_windows = package.loaded["dapui.windows"]
    opened, closed, layouts = {}, 0, {}
    active = {}
    package.loaded.dap = {
      session = function()
        return active
      end,
    }
    package.loaded.dapui = {
      close = function()
        closed = closed + 1
      end,
      open = function(opts)
        opened[#opened + 1] = opts.layout
      end,
    }
    package.loaded["dapui.windows"] = { layouts = layouts }
    spec = dofile(vim.fn.getcwd() .. "/lua/plugins/session.lua")
  end)

  after_each(function()
    package.loaded.dap = original_dap
    package.loaded.dapui = original_ui
    package.loaded["dapui.windows"] = original_windows
  end)

  local function layout(visible)
    return {
      is_open = function()
        return visible
      end,
      opened_wins = {},
    }
  end

  local function save()
    spec.opts.pre_save_cmds[2]()
    spec.opts.save_complete_cmds[1]({ success = true })
  end

  it("does not open a deliberately closed UI during active debugging", function()
    layouts[1], layouts[2] = layout(false), layout(false)
    save()
    assert.equals(1, closed)
    assert.are.same({}, opened)
  end)

  it("restores only the previously visible layout", function()
    layouts[1], layouts[2] = layout(false), layout(true)
    save()
    assert.are.same({ 2 }, opened)
    spec.opts.save_complete_cmds[1]({ success = true })
    assert.are.same({ 2 }, opened)
  end)

  it("preserves explicitly open post-mortem panels without an active session", function()
    active = nil
    layouts[1], layouts[2] = layout(true), layout(false)
    save()
    assert.are.same({ 1 }, opened)
  end)

  it("recovers visible panels if restart returns to this editor", function()
    layouts[1], layouts[2] = layout(false), layout(true)
    spec.opts.pre_save_cmds[2]()
    spec.opts.save_complete_cmds[1]({ success = true, is_restart = true })
    assert.are.same({}, opened)
    assert.is_true(vim.wait(1000, function()
      return #opened > 0
    end))
    assert.are.same({ 2 }, opened)
  end)

  it("recovers a failed restart write immediately", function()
    layouts[1] = layout(true)
    spec.opts.pre_save_cmds[2]()
    spec.opts.save_complete_cmds[1]({ success = false, is_restart = true })
    assert.are.same({ 1 }, opened)
  end)

  it("does not reopen layouts if debugging ends during save", function()
    layouts[1] = layout(true)
    spec.opts.pre_save_cmds[2]()
    active = nil
    spec.opts.save_complete_cmds[1]({ success = true })
    assert.are.same({}, opened)
  end)

  it("does not require an unused debugger while saving", function()
    local old_dap, old_ui = package.preload.dap, package.preload.dapui
    package.loaded.dap, package.loaded.dapui = nil, nil
    local loaded = {}
    package.preload.dap = function()
      loaded[#loaded + 1] = "dap"
      return {}
    end
    package.preload.dapui = function()
      loaded[#loaded + 1] = "dapui"
      return {}
    end
    local ok, err = pcall(save)
    package.preload.dap, package.preload.dapui = old_dap, old_ui
    assert.is_true(ok, err)
    assert.are.same({}, loaded)
  end)

  it("degrades safely if upstream layout visibility state is unavailable", function()
    package.loaded["dapui.windows"] = nil
    save()
    assert.are.same({}, opened)
  end)
end)

describe("session saves preserve debugger layout tabs", function()
  local dapui, first, second, original_win
  local session, config = require("auto-session"), require("auto-session.config")
  local dir, path, root, previous, manual, pre

  before_each(function()
    root, previous, manual, pre =
      config.root_dir, vim.v.this_session, session.manually_named_session, config.pre_save_cmds
    dir = vim.fn.tempname() .. "/"
    config.root_dir, path = dir, dir .. "Panels.vim"
    require("lazy.core.loader").load("nvim-dap-ui", { cmd = "spec" })
    dapui = require("dapui")
    dapui.close()
    original_win = vim.api.nvim_get_current_win()
    first = vim.api.nvim_get_current_tabpage()
    vim.cmd("tabnew")
    second = vim.api.nvim_get_current_tabpage()
    dapui.open({ layout = 2 })
    vim.api.nvim_set_current_tabpage(first)
    dapui.open({ layout = 1 })
  end)

  after_each(function()
    config.root_dir, vim.v.this_session, session.manually_named_session, config.pre_save_cmds =
      root, previous, manual, pre
    if vim.uv.fs_stat(path) then vim.fn.setfperm(path, "rw-------") end
    vim.fn.delete(dir, "rf")
    dapui.close()
    if vim.api.nvim_tabpage_is_valid(second) then
      vim.api.nvim_set_current_tabpage(second)
      vim.cmd("tabclose!")
    end
    if vim.api.nvim_win_is_valid(original_win) then vim.api.nvim_set_current_win(original_win) end
  end)

  local function layout_tab(index)
    for _, win in ipairs(require("dapui.windows").layouts[index].opened_wins) do
      if vim.api.nvim_win_is_valid(win) then return vim.api.nvim_win_get_tabpage(win) end
    end
  end

  it("restores both layouts after a throwing pre-save or extra-command hook", function()
    local function fail()
      error("interrupted session hook")
    end
    config.pre_save_cmds = vim.list_extend(vim.list_slice(pre), { fail })
    assert.is_false(session.save_session("Panels"))
    assert.is_nil(vim.uv.fs_stat(path))
    assert.same({ first, second }, { layout_tab(1), layout_tab(2) })

    config.pre_save_cmds = pre
    local extra = config.save_extra_cmds
    config.save_extra_cmds = { fail }
    local ok, result = pcall(session.save_session, "Panels")
    config.save_extra_cmds = extra
    assert.is_true(ok, result)
    assert.is_false(result)
    assert.equals(1, vim.fn.filereadable(path))
    assert.same({ first, second }, { layout_tab(1), layout_tab(2) })
    assert.equals(original_win, vim.api.nvim_get_current_win())
  end)

  it("restores both tabs after a late read-only failure and on the next save", function()
    assert.is_true(session.save_session("Panels"))
    local script = vim.fn.readfile(path, "b")
    assert.equals(first, layout_tab(1))
    assert.equals(second, layout_tab(2))
    vim.api.nvim_create_autocmd("SessionWritePre", {
      once = true,
      callback = function()
        assert.equals(1, vim.fn.setfperm(path, "r--r--r--"))
      end,
    })
    assert.is_false(session.save_session("Panels"))
    assert.same(script, vim.fn.readfile(path, "b"))
    local failed = { layout_tab(1), layout_tab(2), vim.api.nvim_get_current_win() }
    assert.equals(1, vim.fn.setfperm(path, "rw-------"))
    assert.is_true(session.save_session("Panels"))
    local retried = { layout_tab(1), layout_tab(2), vim.api.nvim_get_current_win() }
    local expected = { first, second, original_win }
    assert.same({ expected, expected }, { failed, retried })
  end)

  it(
    "returns focus to a post-mortem panel after a veto and keeps the other layout hidden",
    function()
      dapui.close({ layout = 2 })
      local win = require("dapui.windows").layouts[1].opened_wins[2]
      vim.api.nvim_set_current_win(win)
      local buf = vim.api.nvim_get_current_buf()
      config.pre_save_cmds = vim.list_extend(vim.list_slice(pre), {
        function()
          return false
        end,
      })
      local results = {}
      local hooks = config.save_complete_cmds
      config.save_complete_cmds = vim.list_extend(vim.list_slice(hooks), {
        function(result)
          results[#results + 1] = result
        end,
      })
      local ok, saved = pcall(session.save_session, "Panels", { is_autosave = true })
      config.save_complete_cmds = hooks
      assert.is_true(ok, saved)
      assert.is_false(saved)
      assert.equals(1, #results)
      assert.equals("veto", results[1].reason)
      assert.is_false(results[1].published)
      assert.is_false(results[1].success)
      assert.is_nil(vim.uv.fs_stat(path))
      assert.equals(first, layout_tab(1))
      assert.is_nil(layout_tab(2))
      assert.equals(buf, vim.api.nvim_get_current_buf())
    end
  )

  it(
    "restores separate layouts in their original tabs without relocating earlier layouts",
    function()
      assert.equals(first, layout_tab(1))
      assert.equals(second, layout_tab(2))
      local spec = dofile(vim.fn.getcwd() .. "/lua/plugins/session.lua")
      assert.same({ "checkhealth" }, config.close_filetypes_on_save)
      require("auto-session.lib").close_ignored_filetypes(config.close_filetypes_on_save)
      spec.opts.pre_save_cmds[2]()
      spec.opts.save_complete_cmds[1]({ success = true })
      assert.equals(first, layout_tab(1))
      assert.equals(second, layout_tab(2))
      assert.equals(original_win, vim.api.nvim_get_current_win())
    end
  )
end)
