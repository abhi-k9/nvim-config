-- Separate editors prevent the reader from inheriting the writer's folds.
local root, phase = unpack(arg)
local api = vim.api
vim.go.loadplugins = true
dofile("tests/minimal_init.lua")
api.nvim_set_current_dir(root)
vim.o.viewdir = root .. "/views"
vim.fn.mkdir(vim.o.viewdir, "p")
local session = require("auto-session")
local config = require("auto-session.config")
config.root_dir, config.auto_save = root .. "/sessions/", false

if phase == "save" then
  local lines = {}
  for i = 1, 100 do
    lines[i] = "line " .. i
  end
  vim.fn.writefile(lines, "fold.ufo")
  vim.fn.writefile({ "other" }, "other.txt")
  vim.cmd.edit("fold.ufo")
  vim.cmd("2,10fold | 15,18fold")
  vim.cmd.vsplit()
  vim.cmd.tabedit("other.txt")
  assert(session.save_session(root))
  vim.cmd.tabfirst()
  vim.cmd("silent mkview!")
  return
end

-- Hold the native client's reply until both windows have handled CursorHold.
local reply
local function server(dispatch)
  local seq, stopped = 0, false
  return {
    request = function(method, _, callback)
      seq = seq + 1
      if method == "textDocument/foldingRange" then
        reply = callback
      else
        vim.schedule(function()
          callback(
            nil,
            method == "initialize" and { capabilities = { foldingRangeProvider = true } } or nil
          )
        end)
      end
      return true, seq
    end,
    notify = function()
      return true
    end,
    is_closing = function()
      return stopped
    end,
    terminate = function()
      stopped = true
      dispatch.on_exit(0, 0)
    end,
  }
end
api.nvim_create_autocmd("BufReadPost", {
  pattern = "*.ufo",
  once = true,
  callback = function(event)
    assert(
      vim.lsp.start({ name = "fold_session", cmd = server, root_dir = root }, { bufnr = event.buf })
    )
  end,
})
assert(session.restore_session(root))
assert(#api.nvim_list_tabpages() == 2)
vim.cmd.tabfirst()
local buf = api.nvim_get_current_buf()
local wins = vim.fn.win_findbuf(buf)
assert(#wins == 2)
assert(vim.wait(3000, function()
  return reply ~= nil
end))
local views = {}
for i, win in ipairs(wins) do
  api.nvim_win_call(win, function()
    vim.fn.winrestview({ lnum = 40 + i, col = 2, topline = 30 + i })
    assert(vim.fn.foldclosedend(2) == 10, "fold was not ready before idle")
    if i == 1 then vim.cmd("silent 2foldopen") end
    views[win] = vim.fn.winsaveview()
    api.nvim_exec_autocmds("CursorHold", { group = "user_fold_persistence", buf = buf })
    assert(vim.fn.foldclosedend(2) == (i == 1 and -1 or 10), "idle changed split " .. i)
    assert(vim.fn.foldclosedend(15) == 18, "missing manual fold in split " .. i)
  end)
end

-- The third range proves the delayed result has been applied. Until the
-- first reply the editor has only manual folds from the view file.
reply(nil, { { startLine = 1, endLine = 9 }, { startLine = 19, endLine = 23 } })
assert(vim.wait(3000, function()
  return vim.fn.foldlevel(20) == 1
end))
for i, win in ipairs(wins) do
  api.nvim_win_call(win, function()
    assert(vim.fn.foldclosedend(2) == (i == 1 and -1 or 10) and vim.fn.foldclosedend(15) == 18)
  end)
end

-- A subsequent update can now match the old provider endpoint. Keep the
-- independent open state and the unrelated manual range in both windows.
reply = nil
vim.cmd("silent write")
assert(vim.wait(3000, function()
  return reply ~= nil
end))
reply(nil, { { startLine = 1, endLine = 10 } })
assert(vim.wait(3000, function()
  return vim.fn.foldlevel(11) == 1
end))
for i, win in ipairs(wins) do
  api.nvim_win_call(win, function()
    assert(vim.fn.foldclosedend(2) == (i == 1 and -1 or 11))
    assert(vim.fn.foldclosedend(15) == 18)
    local view = vim.fn.winsaveview()
    for _, key in ipairs({ "lnum", "col", "topline", "leftcol" }) do
      assert(view[key] == views[win][key], "changed " .. key .. " in split " .. i)
    end
  end)
end
