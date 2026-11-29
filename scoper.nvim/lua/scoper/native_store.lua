-- Adapt the protocol-v1 transaction result to the store contract. Each store
-- instance stays with its editor overlay, including while another root is active.
local M = {}
function M.new(root, fresh)
  local backend = require("scoper.backend")
  local api = backend.state_api or backend.api
  local path = vim.fn.stdpath("data")
    .. "/scoper/"
    .. require("scoper.util").cwd_hash(require("scoper.path").key(root))
    .. ".json"
  local token, blocked, reason
  local messages = {}
  local function request(op, input, expected)
    local ok, result, err, code = pcall(api, root, op, input, expected)
    if not ok then return nil, tostring(result), "io_error" end
    if not result then
      return nil,
        err,
        code == "state_conflict" and "conflict"
          or (code == "unsupported_schema" or code == "corrupt_state") and code
          or "io_error"
    end
    return result
  end
  local function source()
    local result, err, why = request("state.read")
    if not result and why == "corrupt_state" and backend.recovery then
      local plan
      plan, err, why = request("state.recovery-plan")
      if plan then
        result, err, why = request("state.recover", { defaults = fresh() }, plan.version)
        if result then
          table.insert(messages, {
            message = "Scoper: recovered corrupt state. Original saved to " .. result.backup,
            level = vim.log.levels.WARN,
          })
        end
      end
    end
    if not result then return { error = err, reason = why } end
    if type(result.exists) ~= "boolean" then
      return {
        error = "install a Stage 5 CLI with snapshot presence",
        reason = "unsupported_schema",
      }
    end
    return result
  end
  return {
    path = function()
      return path
    end,
    version = function()
      return token
    end,
    error = function()
      return blocked
    end,
    reason = function()
      return reason
    end,
    messages = function()
      local out = messages
      messages = {}
      return out
    end,
    source = source,
    load = function(result)
      result = result or source()
      blocked, reason = result.error, result.reason
      if blocked then
        table.insert(messages, {
          message = "Scoper: " .. blocked .. ". Correct the store and reload.",
          level = vim.log.levels.ERROR,
        })
        return nil
      end
      token = result.version
      -- The editor seeds absent stores with trusted machine-local defaults.
      if not result.exists then return fresh() end
      return result.state
    end,
    save = function(state)
      local result, err, why
      if not blocked and not token then
        local initial = source()
        if initial.error then
          blocked, reason = initial.error, initial.reason
        elseif not initial.exists then
          token = initial.version
        end
      end
      if blocked or not token then
        err, why = blocked or "reload state before saving", reason or "io_error"
      else
        result, err, why =
          request("state.replace", { state = state, editor_fields_only = true }, token)
      end
      if result then
        token = result.version
        return true, nil, "saved"
      end
      table.insert(messages, {
        message = "Scoper: failed to save "
          .. path
          .. " ("
          .. err
          .. "). Local edits are retained.",
        level = vim.log.levels.ERROR,
      })
      return false, err, why
    end,
  }
end
return M
