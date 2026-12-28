-- Prepare debugger settings for :DiagnosticDump. Redaction covers known
-- fields and credential formats. Free-form text can still be sensitive.
-- Limit the work and output even for cyclic or shared Lua tables.
local SECRET = {
  "token",
  "secret",
  "passw",
  "passphrase",
  "pwd",
  "auth",
  "credential",
  "apikey",
  "accesskey",
  "cookie",
  "private",
  "header",
  "clientkey",
  "bearer",
  "connectionstring",
  "envfile",
  "envvars",
  "environmentfile",
  "environmentvariables",
}

local function secret_key(k)
  if type(k) ~= "string" then return false end
  k = k:lower():gsub("[^%w]", "")
  if k == "env" or k == "environment" or k == "pass" then return true end
  for _, name in ipairs(SECRET) do
    if k:find(name, 1, true) then return true end
  end
  return false
end

-- Accept Unix flags and Windows /option:value. A separator without a
-- value can introduce the next argument. Do not consume the next option
-- when the credential was already inline.
local function sensitive_flag(arg, preceding)
  if type(arg) ~= "string" then return false end
  local flag, rest = arg:match("^[-/]%-?([%w_.%-]+)(.*)$")
  if not flag or not secret_key(flag) then return false end
  if preceding then return rest:match("^[=:]?%s*$") end
  return rest:match("^[=:%s]")
end

-- Check every reference to an argument list, even if it also appears
-- under a public key. Iteration can visit a value before the flag it follows.
local function sensitive_argument(list, key, value)
  if type(key) == "string" then
    -- A shell command string has no reliable argument boundaries.
    key = key:lower()
    return type(value) == "string" and (key:match("args$") or key:match("arguments$"))
  end
  if type(key) ~= "number" then return false end
  return sensitive_flag(rawget(list, key - 1), true) or sensitive_flag(value, false)
end

-- A standalone header, assignment or URL can appear anywhere in a launch
-- configuration, including a shared argument list. Inspect only budgeted text.
local function sensitive_text(text)
  if text:match("^%s*[Bb][Ee][Aa][Rr][Ee][Rr]%s+%S") then return true end
  for param in text:gmatch("[?&#]([%w_.%-]+)=") do
    if secret_key(param) then return true end
  end
  local key = text:match("^%s*([%w_.%-]+)%s*[:=]")
  return (key and secret_key(key)) or text:find("://[^%s/?#@]+@")
end

-- Cache only subgraphs whose result cannot depend on the entry point.
-- A self-edge is always a cycle. For longer cycles, propagate the depth of
-- the earliest ancestor reached. Sharing is safe again above that ancestor.
-- Budgets cap work even for dense cycles with many distinct simple paths.
local M = {}
local function snapshot(value, raw, redact_all, ancestors)
  ancestors = ancestors or {}
  local public, hidden = {}, {}
  local fields, bytes = 8192, 128 * 1024

  local function copy(input, hide_all, depth)
    if type(input) ~= "table" then
      if hide_all then return "<redacted>" end
      if type(input) == "string" then
        bytes = bytes - #input
        if bytes < 0 then return "<truncated>" end
        if not raw and sensitive_text(input) then return "<redacted>" end
      end
      return input
    end
    local cache = hide_all and hidden or public
    if ancestors[input] then
      if raw then return cache[input] end
      return "<cycle>", tonumber(ancestors[input]) or 0
    end
    if cache[input] then return cache[input] end
    if depth > 64 then return "<truncated>" end

    ancestors[input] = depth
    local out, earliest = {}, math.huge
    local siblings = {}
    -- Raw inspection preserves shared and circular references for vim.inspect.
    if raw then cache[input] = out end
    -- Inspect stored settings without invoking a configuration’s __pairs hook.
    for k, val in next, input do
      fields = fields - 1
      if type(k) == "string" then bytes = bytes - #k end
      if fields < 0 or bytes < 0 then
        out["<truncated>"] = true
        break
      end
      local hide = not raw and (hide_all or secret_key(k) or sensitive_argument(input, k, val))
      -- Siblings with the same visibility have identical ancestors, even
      -- when entering a cycle. Keep these results local to this parent.
      local mode = hide and hidden or public
      local same = siblings[mode]
      local child, edge
      if same and same[val] then
        child = same[val]
      else
        child, edge = copy(val, hide, depth + 1)
        if edge and edge <= depth + 1 and type(child) == "table" then
          siblings[mode] = same or {}
          siblings[mode][val] = child
        end
      end
      -- Do not let vim.inspect walk an unbounded graph via a table key.
      if type(k) == "table" then k = "<table key>" end
      out[k] = child
      if edge and not rawequal(input, val) then earliest = math.min(earliest, edge) end
    end
    ancestors[input] = nil
    if earliest > depth then cache[input] = out end
    return out, earliest
  end
  return (copy(value, redact_all, 1))
end

function M.redact(value, redact_all, ancestors)
  return snapshot(value, false, redact_all, ancestors)
end

function M.inspect(value, raw)
  return vim.inspect(snapshot(value, raw))
end

return M
