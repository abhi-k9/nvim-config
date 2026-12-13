-- Preflight for scripts/offline-seed.py: lists what the config would
-- still download on its next start (missing plugins, Mason packages,
-- treesitter parsers), so a seed isn't built from an incomplete install.
--
--   nvim --headless "+luafile scripts/offline-seed-check.lua"
--
-- Writes {"version":1,"missing":[...]} (one "missing <kind> <name>" string
-- per gap) to $OFFLINE_SEED_CHECK_OUT, or stdout, and exits 0. On any error
-- it writes {"version":1,"error":"..."} and exits 1: a check that couldn't
-- look must never read as "complete".

local function check()
  local out = {}
  local function missing(kind, name)
    out[#out + 1] = ("missing %s %s"):format(kind, name)
  end

  for _, name in ipairs(require("config.plugin_spec").missing()) do
    missing("plugin", name)
  end

  -- Use the same merged options as startup and health, before host tool
  -- availability filters out requirements on the machine building a seed.
  local intent = require("config.tool_intent")
  local declared = intent.resolved()
  if #declared.servers > 0 or #declared.packages > 0 then
    -- Mason exposes local server aliases. Loading mason-lspconfig just to
    -- inspect them also starts its registry refresh and LSP activation.
    local registry = require("mason-registry")
    local mapping = #declared.servers > 0
      and intent.registry_mapping(registry.get_all_package_specs())
    local wanted = intent.packages(declared.servers, declared.packages, mapping)
    vim.list_extend(out, intent.missing_packages(wanted, registry))
  end

  local parsers = declared.parsers
  if intent.parser_provisioning(parsers) then
    local installed = {}
    for _, lang in ipairs(require("nvim-treesitter.config").get_installed("parsers")) do
      installed[lang] = true
    end
    for _, lang in ipairs(parsers) do
      if not installed[lang] then missing("parser", lang) end
    end
  end

  table.sort(out)
  return out
end

local ok, res = pcall(check)
local report = ok and { version = 1, missing = res } or { version = 1, error = tostring(res) }
local text = vim.json.encode(report)
local file = vim.env.OFFLINE_SEED_CHECK_OUT
local wrote = true
if file and file ~= "" then
  wrote = pcall(vim.fn.writefile, { text }, file)
else
  io.stdout:write(text .. "\n")
end
vim.cmd(ok and wrote and "qa!" or "cquit 1")
