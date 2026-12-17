-- Shared by tests that drive a real Neovim input loop over Msgpack-RPC.
local M = {}

function M.start(command, opts)
  local editor = {}
  editor.id = vim.fn.jobstart(
    command,
    vim.tbl_extend("force", opts or {}, {
      rpc = true,
      on_exit = function(_, status)
        editor.status = status
      end,
    })
  )
  assert(editor.id > 0, "failed to start embedded editor")
  return editor
end

function M.eval(editor, code, ...)
  return vim.rpcrequest(editor.id, "nvim_exec_lua", code, { ... })
end

function M.keys(editor, input)
  assert(vim.rpcrequest(editor.id, "nvim_input", input) == #input, "incomplete input: " .. input)
end

function M.wait_for(editor, code, timeout, interval)
  local value
  local ready = vim.wait(timeout, function()
    -- A missing result crosses RPC as truthy vim.NIL. Preserve real values
    -- (including labels) so callers needn't sample changing UI state twice.
    value = M.eval(editor, code)
    return value and value ~= vim.NIL
  end, interval)
  if ready then return value end
end

local function wait_for_exit(editor)
  -- jobstop can invalidate the job ID before jobwait runs. Each child
  -- owns its exit callback, even across a quit and restart in one test.
  assert(
    vim.wait(5000, function()
      return editor.status ~= nil
    end, 10),
    "embedded editor did not exit"
  )
  return editor.status
end

function M.quit(editor)
  vim.rpcnotify(editor.id, "nvim_command", "qall")
  assert(wait_for_exit(editor) == 0, "editor exited with " .. tostring(editor.status))
end

-- A deliberate crash must leave the swap behind. Wait for the actual
-- process to exit before another editor checks the PID in its header.
function M.crash(editor)
  assert(vim.uv.kill(vim.fn.jobpid(editor.id), 9))
  assert(wait_for_exit(editor) > 0, "expected a forced exit")
end

function M.stop(editor)
  if not editor or editor.status ~= nil then return end
  vim.fn.jobstop(editor.id)
  wait_for_exit(editor)
end

return M
