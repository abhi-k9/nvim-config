-- Both sides of a real :restart! use this init. Neither process receives
-- the other's Lua state. The new one must auto-restore the completed save.
local review = vim.env.RESTART_MODE == "review"
local restarted = vim.v.startreason == "restart!"
local root = vim.fn.getcwd() .. "/.git/"
vim.env.AUTOSESSION_UNIT_TESTING, vim.env.NVIM = "1", nil
local tests = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)))
dofile(tests .. "/minimal_init.lua")
local config = require("auto-session.config")
config.root_dir, config.suppressed_dirs = root .. "sessions/", {}
config.auto_save, config.auto_restore = not restarted, true

local atomic = require("auto-session.atomic")
local save = atomic.save
atomic.save = function(...)
  vim.fn.writefile({ "writer" }, root .. "events", "a")
  return save(...)
end

local function ready()
  local lib = package.loaded["diffview.lib"]
  return lib and lib.get_current_view() and vim.t.git_review
end

local function run()
  if restarted then
    assert(#vim.api.nvim_list_tabpages() == 2, "missing second tab")
    if review then
      assert(vim.wait(4000, ready), "review did not reopen")
      require("config.git_review").close()
      assert(vim.fn.expand("%:t") == "b.txt", "lost source")
    else
      assert(not package.loaded["diffview.session"], "loaded Diffview")
      assert(vim.fn.expand("%:t") == "a.txt", "lost active tab")
      vim.cmd.tabprevious()
      assert(vim.fn.expand("%:t") == "b.txt", "lost first tab")
    end
    return
  end
  vim.cmd.edit("b.txt")
  if review then
    vim.cmd.DiffviewOpen()
    assert(vim.wait(4000, ready), "review did not open")
  else
    vim.cmd.tabedit("a.txt")
    require("lazy").load({ plugins = { "nvim-dap-ui" } })
    local ui = require("dapui")
    ui.open({ layout = 1 })
    assert(require("dapui.windows").layouts[1]:is_open())
    ui.open = function()
      vim.fn.writefile({ "reopened DAP during shutdown" }, root .. "events", "a")
    end
  end
  vim.api.nvim_create_autocmd({ "SessionWritePre", "SessionWritePost" }, {
    callback = function(ev)
      vim.fn.writefile({ ev.event }, root .. "events", "a")
      if ev.event == "SessionWritePre" then vim.uv.sleep(300) end
    end,
  })
  vim.api.nvim_feedkeys("ZR", "mx", false)
end

vim.api.nvim_create_autocmd("VimEnter", {
  once = true,
  callback = vim.schedule_wrap(function()
    local ok, err = pcall(run)
    if restarted or not ok then
      vim.fn.writefile({ ok and "restored" or tostring(err) }, root .. "restarted")
      vim.cmd("qa!")
    end
  end),
})
