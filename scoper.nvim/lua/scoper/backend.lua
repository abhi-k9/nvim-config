-- Selected once per editor so a pending job or dirty overlay cannot switch
-- writers during a project settings reload. Only setup options reach here.
local M = { name = "legacy" }
local configured

local function discover(opts)
  local exe = opts.executable or vim.fn.exepath("scoper")
  assert(
    type(exe) == "string"
      and vim.fn.executable(exe) == 1
      and require("scoper.path").is_absolute(vim.fs.normalize(exe)),
    "set backend.executable to the absolute CLI path"
  )
  local library = opts.library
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
  local capture = require("scoper.native").load(library)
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
  local worker = require("scoper.native_worker")(library)
  M.recovery = vim.tbl_contains(version.capabilities, "state.recovery-plan")
    and vim.tbl_contains(version.capabilities, "state.recover")
  M.state_api = require("scoper.native_transaction")(library) or api
  M.capture, M.api, M.worker, M.library, M.name = capture, api, worker, library, "rust"
end

function M.setup(opts)
  if configured then return end
  configured = true
  if not opts or opts.mode == "legacy" then return end
  local ok, err = pcall(discover, opts)
  if not ok then
    M.diagnostic = tostring(err)
    vim.notify(
      "Scoper is using Lua: "
        .. M.diagnostic
        .. ". Check the matched CLI/library paths and restart.",
      vim.log.levels.WARN
    )
  end
end
return M
