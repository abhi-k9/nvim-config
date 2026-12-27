describe("session saves preserve debugger UI visibility", function()
  local original_dap, original_ui, spec, resumed

  before_each(function()
    original_dap, original_ui = package.loaded.dap, package.loaded.dapui
    resumed = 0
    package.loaded.dapui = {
      suspend = function()
        return function()
          resumed = resumed + 1
        end
      end,
    }
    spec = dofile(vim.fn.getcwd() .. "/lua/plugins/session.lua")
  end)

  after_each(function()
    package.loaded.dap, package.loaded.dapui = original_dap, original_ui
  end)

  local function save()
    spec.opts.pre_save_cmds[2]()
    spec.opts.save_complete_cmds[1]({ success = true })
  end

  it("consumes the callback once even on duplicate completion", function()
    save()
    spec.opts.save_complete_cmds[1]({ success = true })
    assert.equals(1, resumed)
  end)

  it("defers recovery until a restart returns to this editor", function()
    spec.opts.pre_save_cmds[2]()
    spec.opts.save_complete_cmds[1]({ success = true, is_restart = true })
    assert.equals(0, resumed)
    assert.is_true(vim.wait(1000, function()
      return resumed == 1
    end))
  end)

  it("recovers a failed restart write immediately", function()
    spec.opts.pre_save_cmds[2]()
    spec.opts.save_complete_cmds[1]({ success = false, is_restart = true })
    assert.equals(1, resumed)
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

  it("closes an older UI without guessing which panels to reopen", function()
    local closed = 0
    package.loaded.dapui = {
      close = function()
        closed = closed + 1
      end,
      open = function()
        resumed = resumed + 1
      end,
    }
    save()
    assert.equals(1, closed)
    assert.equals(0, resumed)
  end)

  it("clears failed recovery before a later save", function()
    local notify, messages = vim.notify, {}
    vim.notify = function(message)
      messages[#messages + 1] = message
    end
    local suspend = package.loaded.dapui.suspend
    local ok, err = pcall(function()
      package.loaded.dapui.suspend = function()
        error("failed to hide")
      end
      save()
      package.loaded.dapui.suspend = function()
        return function()
          error("failed to recover")
        end
      end
      save()
      package.loaded.dapui.suspend = suspend
      save()
    end)
    vim.notify = notify
    assert.is_true(ok, err)
    assert.matches("failed to hide", messages[1])
    assert.matches("failed to recover", messages[2])
    assert.equals(1, resumed)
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
    local element = index == 1 and dapui.elements.scopes or dapui.elements.repl
    local win = vim.fn.win_findbuf(element.buffer())[1]
    if win then return vim.api.nvim_win_get_tabpage(win) end
  end

  it("keeps all panels closed when saving a deliberately hidden UI", function()
    dapui.close()
    assert.is_true(session.save_session("Panels"))
    assert.is_nil(layout_tab(1))
    assert.is_nil(layout_tab(2))
  end)

  it("restores only the visible tray when there is no active debugger", function()
    dapui.close(1)
    assert.is_true(session.save_session("Panels"))
    assert.is_nil(layout_tab(1))
    assert.equals(second, layout_tab(2))
    assert.equals(original_win, vim.api.nvim_get_current_win())
  end)

  it("respects a new panel choice made before the save completes", function()
    local hooks = require("config.session_panels")()
    hooks.close()
    assert.is_nil(layout_tab(1))
    assert.is_nil(layout_tab(2))
    vim.api.nvim_set_current_tabpage(second)
    dapui.open(1)
    local pane = vim.fn.bufwinid(dapui.elements.scopes.buffer())
    vim.api.nvim_set_current_win(pane)
    hooks.complete({ success = false })
    assert.is_nil(layout_tab(2))
    assert.equals(second, layout_tab(1))
    assert.equals(pane, vim.api.nvim_get_current_win())
  end)

  it("does not restore a deliberately closed UI after a restart is refused", function()
    local hooks = require("config.session_panels")()
    hooks.close()
    hooks.complete({ success = true, is_restart = true })
    dapui.close()
    local drained = false
    vim.schedule(function()
      drained = true
    end)
    assert.is_true(vim.wait(1000, function()
      return drained
    end))
    assert.is_nil(layout_tab(1))
    assert.is_nil(layout_tab(2))
  end)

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
      local win = vim.fn.bufwinid(dapui.elements.breakpoints.buffer())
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
