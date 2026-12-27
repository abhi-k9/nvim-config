-- Build fresh nvim-dap defaults without writing to its registries. Keep the
-- project root callable so launches follow a directory change after setup.
local Settings = require("config.settings")

local function adapters(mason_bin, mason_packages, is_windows)
  local defaults = {}
  -- Each adapter key matches the "type" in launch.json. Mason package names
  -- live in lua/plugins/mason.lua.
  -- On Windows, uv.spawn cannot run Mason's .cmd wrappers directly. Launch the
  -- native executable or runtime with separate arguments to preserve paths.
  local function mason_exe(name, package, ...)
    if is_windows then return vim.fs.joinpath(mason_packages, package, ...) end
    return vim.fs.joinpath(mason_bin, name)
  end

  -- Keep Microsoft's C/C++ adapter in this process group on Windows
  -- to avoid opening a separate console.
  defaults.cppdbg = {
    id = "cppdbg",
    type = "executable",
    command = mason_exe(
      "OpenDebugAD7",
      "cpptools",
      "extension",
      "debugAdapters",
      "bin",
      "OpenDebugAD7.exe"
    ),
    options = { detached = not is_windows },
  }

  -- CodeLLDB starts a TCP server. nvim-dap picks a free port and passes
  -- the same value to the server process and the connecting client.
  defaults.codelldb = {
    type = "server",
    port = "${port}",
    -- Cold starts on Windows can outlast the default retry window.
    -- Allow 40 retries at 250 ms each without delaying a successful start.
    options = { max_retries = 40 },
    executable = {
      command = mason_exe("codelldb", "codelldb", "extension", "adapter", "codelldb.exe"),
      args = { "--port", "${port}" },
      detached = not is_windows,
    },
  }

  -- debugpy.listen() starts its own adapter. A socket attach connects to
  -- that server directly. Launch, process ID attach and reverse connections
  -- need a separate adapter that communicates over standard input and output.
  defaults.python = function(callback, config)
    local connect = config.request == "attach" and (config.connect or config)
    if connect and connect.port then
      callback({
        type = "server",
        host = connect.host or "127.0.0.1",
        port = connect.port,
      })
    else
      callback({
        type = "executable",
        command = mason_exe("debugpy-adapter", "debugpy", "venv", "Scripts", "python.exe"),
        args = is_windows and { "-m", "debugpy.adapter" } or nil,
        options = is_windows and { detached = false } or nil,
      })
    end
  end

  -- The Bash adapter is a Node program. On Windows, start it through Node
  -- and point the launch configuration below at the package's own bashdb.
  local node = is_windows and vim.fn.exepath("node.exe") or ""
  defaults.bashdb = {
    type = "executable",
    command = is_windows and (node ~= "" and node or "node.exe") or mason_exe("bash-debug-adapter"),
    args = is_windows
        and {
          vim.fs.joinpath(mason_packages, "bash-debug-adapter", "extension", "out", "bashDebug.js"),
        }
      or nil,
    options = is_windows and { detached = false } or nil,
    name = "bashdb",
  }
  return defaults
end

local function native_launches(dap, root)
  -- Fallbacks let users debug without writing a launch.json. The picker
  -- sorts providers by name, so dap.global appears before dap.launch.json.
  -- For cppdbg, debug.mimode selects the backend. Install GDB on PATH if
  -- using the Linux or Windows default. macOS defaults to LLDB.
  local default_mimode = Settings.get("debug.mimode", vim.fn.has("mac") == 1 and "lldb" or "gdb")

  -- Return dap.ABORT when the user cancels or accepts the directory.
  -- An empty string would still start the adapter with an invalid program.
  local function ask_program()
    local path = vim.fn.input("Path to executable: ", root() .. "/", "file")
    if path == "" or vim.fn.isdirectory(path) == 1 then return dap.ABORT end
    return path
  end

  local pick_process = require("dap.utils").pick_process
  return {
    {
      name = "‹fallback› Pick executable (cppdbg)",
      type = "cppdbg",
      request = "launch",
      program = ask_program,
      cwd = root,
      stopAtEntry = false,
      MIMode = default_mimode,
      setupCommands = default_mimode == "gdb" and {
        {
          description = "Enable pretty-printing for gdb",
          text = "-enable-pretty-printing",
          ignoreFailures = true,
        },
      } or nil,
    },
    {
      name = "‹fallback› Attach to process (cppdbg)",
      type = "cppdbg",
      request = "attach",
      program = ask_program,
      processId = pick_process,
      MIMode = default_mimode,
    },

    -- CodeLLDB expects stopOnEntry and pid where cppdbg uses stopAtEntry
    -- and processId. Its "console" setting routes output to the DAP REPL and
    -- avoids a possible runInTerminal hang on Windows.
    {
      name = "‹fallback› Pick executable (codelldb)",
      type = "codelldb",
      request = "launch",
      program = ask_program,
      cwd = root,
      stopOnEntry = false,
      terminal = Settings.get("debug.codelldb_terminal", "console"),
      -- Skip eager symbol loading. The additional symbols.load-on-demand
      -- option in docs/templates/dap/launch.json.example can affect named
      -- breakpoints and type lookups, so leave it to individual projects.
      initCommands = Settings.get(
        "debug.codelldb_init_commands",
        { "settings set target.preload-symbols false" }
      ),
    },
    {
      name = "‹fallback› Attach to process (codelldb)",
      type = "codelldb",
      request = "attach",
      pid = pick_process,
      cwd = root,
    },
  }
end

-- This interpreter runs the user's program. The adapter runs in Mason's venv.
local function python_path(root, is_windows)
  local python = Settings.get("debug.python")
  if type(python) == "function" then python = python(root()) end
  if python ~= nil then
    assert(
      type(python) == "string" and python ~= "",
      "debug.python must return an interpreter path"
    )
    return python
  end
  -- Interpreter inside an environment root (venv or conda layout).
  local function env_python(directory)
    if not directory or directory == "" then return nil end
    local candidates = is_windows and { "Scripts/python.exe", "python.exe" }
      or { "bin/python", "bin/python3" }
    for _, rel in ipairs(candidates) do
      local path = vim.fs.joinpath(directory, rel)
      if vim.fn.executable(path) == 1 then return path end
    end
  end
  -- Prefer an activated environment, then a virtual environment under
  -- the debug root. Fall back to a working Python on PATH.
  local cwd = root()
  local interpreter = env_python(os.getenv("VIRTUAL_ENV"))
    or env_python(os.getenv("CONDA_PREFIX"))
    or env_python(vim.fs.joinpath(cwd, ".venv"))
    or env_python(vim.fs.joinpath(cwd, "venv"))
  if interpreter then return interpreter end
  local tools = require("config.tooling")
  for _, bin in ipairs(tools.python_candidates()) do
    local path = tools.python_path(bin)
    if path then return path end
  end
  error("No Python interpreter found; install Python or set debug.python")
end

local function shell_launch(root, mason_packages)
  -- The adapter uses named pipes to communicate with its bundled bashdb.
  -- It requires bash, cat, mkfifo and pkill on PATH, including on Windows.
  local bashdb_dir =
    vim.fs.joinpath(mason_packages, "bash-debug-adapter", "extension", "bashdb_dir")
  return {
    name = "‹fallback› Run current script (bashdb)",
    type = "bashdb",
    request = "launch",
    program = "${file}",
    cwd = root,
    pathBashdb = vim.fs.joinpath(bashdb_dir, "bashdb"),
    pathBashdbLib = bashdb_dir,
    pathBash = "bash",
    pathCat = "cat",
    pathMkfifo = "mkfifo",
    pathPkill = "pkill",
    env = {},
    args = {},
  }
end

---@param root fun(): string
return function(dap, root)
  local settings = package.loaded["mason.settings"]
  local mason_root = Settings.get("debug.mason_root")
    or settings and settings.current and settings.current.install_root_dir
    or vim.fs.joinpath(vim.fn.stdpath("data"), "mason")
  local mason_bin = vim.fs.joinpath(mason_root, "bin")
  local mason_packages = vim.fs.joinpath(mason_root, "packages")
  local is_windows = vim.fn.has("win32") == 1
  local defaults = adapters(mason_bin, mason_packages, is_windows)
  if Settings.get("debug.fallbacks", true) == false then return defaults end

  -- Each filetype owns its lists, including nested arguments and commands.
  local cpp = native_launches(dap, root)
  local fallbacks = {
    cpp = cpp,
    c = vim.deepcopy(cpp),
    rust = vim.deepcopy(cpp),
    python = {
      {
        name = "‹fallback› Launch current file (debugpy)",
        type = "python",
        request = "launch",
        program = "${file}",
        cwd = root,
        pythonPath = function()
          return python_path(root, is_windows)
        end,
      },
    },
    sh = { shell_launch(root, mason_packages) },
    bash = { shell_launch(root, mason_packages) },
  }
  return defaults, fallbacks
end
