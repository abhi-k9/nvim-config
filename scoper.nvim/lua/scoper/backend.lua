-- Selected once per editor so a pending job or dirty overlay cannot switch
-- writers during a project settings reload. Only setup options reach here.
local M = { name = "legacy" }
local configured

-- v0.1.0 treats glob spellings as additional literal directories and uses
-- a different exclusion base for individually included external files.
-- Keep matching and database filtering on the same semantics for these scopes.
local function supported(root, scope)
  local path = require("scoper.path")
  for _, entry in ipairs(scope.include or {}) do
    if path.is_glob(entry) then return false end
    if
      #(scope.exclude or {}) > 0
      and not path.key_under(path.key(path.absolute(entry, root)), path.key(root))
    then
      return false
    end
  end
  return true
end

function M.worker_for(root, scope)
  if M.worker and supported(root, scope) then return M.worker end
end

local function discover(opts)
  local exe = opts.executable or vim.fn.exepath("scoper")
  assert(
    type(exe) == "string"
      and vim.fn.executable(exe) == 1
      and require("scoper.path").is_absolute(vim.fs.normalize(exe)),
    "set backend.executable to the absolute CLI path"
  )
  local sibling = vim.fn.has("win32") == 1 and "scoper_nvim.dll"
    or vim.fn.has("mac") == 1 and "libscoper_nvim.dylib"
    or "libscoper_nvim.so"
  local library = opts.library or vim.fs.joinpath(vim.fs.dirname(exe), sibling)
  assert(
    type(library) == "string" and require("scoper.path").is_absolute(vim.fs.normalize(library)),
    "set backend.library to the absolute matched library path"
  )
  local function call(argv, request)
    local result = vim
      .system(argv, {
        text = true,
        stdin = request and vim.json.encode(request),
        env = { SCOPER_LEGACY_DIR = vim.fn.stdpath("data") .. "/scoper" },
      })
      :wait(5000)
    local reply = vim.json.decode(result.stdout or "")
    assert(reply.protocol == 1, "expected Scoper protocol 1")
    if not reply.ok then return nil, reply.error.message, reply.error.code end
    assert(result.code == 0 and result.signal == 0, "Scoper process failed")
    return assert(reply.result)
  end
  local version = assert(call({ exe, "version", "--json" }))
  assert(vim.tbl_contains(version.protocols, 1), "expected protocol 1")
  assert(
    version.version == "0.1.0"
      and vim.tbl_contains(version.state_replace_options or {}, "editor_fields_only"),
    "install the Stage 5 CLI with lossless editor transactions"
  )
  for _, op in ipairs({ "scope.match", "scope.excluded_directory", "state.read", "state.replace" }) do
    assert(vim.tbl_contains(version.capabilities, op), "missing capability " .. op)
  end
  local function api(root, op, input, version_token)
    return call({ exe, "api", "--protocol", "1" }, {
      protocol = 1,
      project_root = root,
      op = op,
      input = input or vim.empty_dict(),
      if_version = version_token,
    })
  end
  local native_api = require("scoper.native")
  local lib = native_api.open(library)
  local capture = native_api.matcher(lib)
  local root = vim.fs.joinpath(vim.fn.getcwd(-1, -1), "scoper[probe]")
  local probe =
    { enabled = true, definition = { include = { "src/**/*.c" }, exclude = { "ignored" } } }
  local native = capture(root, probe)
  local reply = assert(
    api(root, "scope.match", { snapshot = probe, paths = { "src/ok.c", "src/ignored/x.c" } })
  )
  assert(
    vim.deep_equal(reply.matches, { true, false })
      and native.matches("src/ok.c")
      and not native.matches("src/ignored/x.c"),
    "matched CLI/library with the Stage 5 literal-root fix required"
  )
  local worker = require("scoper.native_worker")(lib)
  assert(
    vim.tbl_contains(version.capabilities, "state.recovery-plan")
      and vim.tbl_contains(version.capabilities, "state.recover"),
    "install the released CLI with guarded recovery"
  )
  local state_api = require("scoper.native_transaction")(lib)
  M.state_api, M.recovery = state_api, true
  M.capture = function(cwd, snapshot)
    if supported(cwd, snapshot.definition) then return capture(cwd, snapshot) end
  end
  M.api, M.worker, M.library, M.name = api, worker, library, "rust"
end

function M.setup(opts)
  if configured then return end
  configured = true
  if type(opts) ~= "table" or opts.mode ~= "rust" then return end
  local ok, err = pcall(discover, opts)
  if not ok then
    M.diagnostic = tostring(err)
    vim.api.nvim_echo({
      {
        "Scoper is using Lua: "
          .. M.diagnostic
          .. ". Check the matched CLI/library paths and restart.",
        "WarningMsg",
      },
    }, true, {})
  end
end
return M
