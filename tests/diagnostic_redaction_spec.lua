local redact = require("config.diagnostics").redact

describe("diagnostic redaction of shared tables", function()
  it("copies both siblings", function()
    local shared = { label = "same" }
    local result = redact({ a = shared, b = shared })
    assert.same({ a = { label = "same" }, b = { label = "same" } }, result)
  end)

  it("uses each path's redaction rules and preserves real cycles in the input", function()
    local shared = { label = "sample", api_key = "synthetic" }
    shared.self = shared
    local public, private = { public = shared }, { env = shared }
    local visible = { label = "sample", api_key = "<redacted>", self = "<cycle>" }
    local hidden = { label = "<redacted>", api_key = "<redacted>", self = "<cycle>" }

    for _, branches in ipairs({ { public, private }, { private, public } }) do
      -- Nest each path under a separate array entry to exercise both visit orders.
      local result = redact(branches)
      for i, branch in ipairs(branches) do
        assert.same(branch.public and { public = visible } or { env = hidden }, result[i])
      end
    end
    assert.equals("sample", shared.label)
    assert.equals("synthetic", shared.api_key)
    assert.is_true(shared.self == shared and public.public == shared and private.env == shared)
  end)
end)

local function layered(cyclic)
  local t = { label = "shared" }
  if cyclic then t.self = t end
  for _ = 1, 15 do
    t = { a = t, b = t }
  end
  return t
end

local function count_tables(root)
  local seen = {}
  local function visit(value)
    if type(value) ~= "table" or seen[value] then return end
    seen[value] = true
    for _, child in pairs(value) do
      visit(child)
    end
  end
  visit(root)
  return vim.tbl_count(seen)
end

describe("debugger launch arguments", function()
  it("keeps ordinary paths and options following inline credentials visible", function()
    local arguments =
      { "/data/input", "/token:value", "--verbose", "/output:log", "--pass", "hidden" }
    assert.same(
      { "/data/input", "<redacted>", "--verbose", "/output:log", "--pass", "<redacted>" },
      redact(arguments)
    )
  end)

  it(
    "hides inline secrets and values after sensitive flags without changing shared lists",
    function()
      local args = { "--log", "--api-key", "private-value", "--auth=Bearer abc", "--verbose" }
      local input = { args = args, labels = args, nested = { runtimeArgs = { "--token=abc" } } }
      local copy = redact(input)
      assert.same({ "--log", "--api-key", "<redacted>", "<redacted>", "--verbose" }, copy.args)
      assert.same({ "<redacted>" }, copy.nested.runtimeArgs)
      assert.same(copy.args, copy.labels)
      assert.equals("<redacted>", redact({ args = "run --token xyz" }).args)
      assert.equals("private-value", args[3])
    end
  )
end)

describe("bounded diagnostic redaction", function()
  it("copies each distinct table in a layered configuration once", function()
    local input = layered()
    local copy = redact(input)
    assert.equals(16, count_tables(input))
    assert.equals(16, count_tables(copy))
    for _ = 1, 15 do
      assert.is_true(copy ~= input and copy.a == copy.b)
      input, copy = input.a, copy.a
    end
    copy.label = "changed"
    assert.equals("shared", input.label)
  end)

  it("shares branches above both self-cycles and multi-node cycles", function()
    for _, self_cycle in ipairs({ true, false }) do
      local input = layered(true)
      local leaf = input
      for _ = 1, 15 do
        leaf = leaf.a
      end
      if not self_cycle then leaf.self = { next = leaf } end
      local copy = redact(input)
      assert.equals(count_tables(input), count_tables(copy))
      assert.is_true(#vim.inspect(copy) < 2048)
      for _ = 1, 15 do
        copy = copy.a
      end
      assert.equals("<cycle>", self_cycle and copy.self or copy.self.next)
    end
  end)

  it("limits dense cyclic graphs and very deep chains", function()
    local root = {}
    local leaf = root
    for _ = 1, 100 do
      local next_node = {}
      leaf.left, leaf.right = next_node, next_node
      leaf = next_node
    end
    assert.matches("<truncated>", vim.inspect(redact(root)))
    local nodes = {}
    for i = 1, 10 do
      nodes[i] = {}
    end
    for _, node in ipairs(nodes) do
      for i, target in ipairs(nodes) do
        node[i] = target
      end
    end
    local copy = redact(nodes[1])
    assert.is_true(count_tables(copy) <= 8193)
    assert.matches("<truncated>", vim.inspect(copy))
  end)

  it("keeps public and env copies separate in either order", function()
    local shared = { nested = { label = "public", token = "synthetic" } }
    local public, private = { public = shared }, { env = shared }
    for _, branches in ipairs({ { public, private }, { private, public } }) do
      local result = redact(branches)
      for i, branch in ipairs(branches) do
        local copy = branch.public and result[i].public or result[i].env
        assert.equals(branch.public and "public" or "<redacted>", copy.nested.label)
        assert.equals("<redacted>", copy.nested.token)
      end
    end
    assert.same({ nested = { label = "public", token = "synthetic" } }, shared)
  end)

  it("cuts only the back-edge when entering a cycle from either root", function()
    local a, b = { label = "a" }, { label = "b" }
    a.next, b.next = b, a
    for _, roots in ipairs({ { a, b }, { b, a } }) do
      local result = redact(roots)
      for i, root in ipairs(roots) do
        assert.same({
          label = root.label,
          next = { label = root.next.label, next = "<cycle>" },
        }, result[i])
      end
    end
    assert.is_true(a.next == b and b.next == a)
  end)
end)

describe("diagnostic dump of a shared DAP configuration", function()
  local dir, stdpath, dap
  before_each(function()
    dir, stdpath, dap = vim.fn.tempname(), vim.fn.stdpath, package.loaded.dap
    vim.fn.stdpath = function(kind)
      if kind == "log" then return dir end
      return stdpath(kind)
    end
  end)

  after_each(function()
    vim.fn.stdpath, package.loaded.dap = stdpath, dap
    vim.fn.delete(dir, "rf")
  end)

  it("redacts cppdbg environment rows and env dictionaries unless explicitly raw", function()
    local config = {
      type = "cppdbg",
      environment = { { name = "API_TOKEN", value = "sample-row-value" } },
      env = { OTHER = "sample-map-value" },
    }
    package.loaded.dap = {
      session = function()
        return { config = config }
      end,
    }
    for _, raw in ipairs({ false, true }) do
      vim.cmd(raw and "DiagnosticDump!" or "DiagnosticDump")
      local path = assert(vim.fn.globpath(dir, "diagnostic_*.txt", false, true)[1])
      local text = table.concat(vim.fn.readfile(path), "\n")
      vim.fn.delete(path)
      assert.is_truthy(text:find("cppdbg", 1, true))
      for _, marker in ipairs({ "sample-row-value", "sample-map-value" }) do
        assert.equals(raw, text:find(marker, 1, true) ~= nil)
      end
    end
  end)

  it("protects environment variants, headers and credentials in the default dump", function()
    local protected = {
      args = {
        "/PASSWORD:sample-windows",
        "/api-key",
        "sample-flag",
        "--pass=sample-short",
        "--env",
        "USER=sample-env",
        "--token:",
        "sample-colon",
        "ACCESS_TOKEN=sample-assignment",
        "-H",
        "Authorization: Bearer sample-auth",
        "proxy-authorization: Basic sample-proxy",
        "--service=https://example.invalid/run?mode=debug&access_token=sample-query",
        "https://example.invalid/#api-key=sample-fragment",
        "Bearer sample-bearerarg",
        "--service=https://user:sample-url@example.invalid/resource",
      },
      Env = { NORMAL = "sample-variable" },
      ENVIRONMENT = { { value = "sample-row" } },
      envFile = "sample-path",
      environmentVariables = { ROOT = "sample-daprow" },
      environment_file = "sample-filename",
      launch = { programArguments = "run sample-arguments" },
      env_vars = { NAME = "sample-setting" },
      headers = { ["X-Custom"] = "sample-header" },
      httpHeader = "sample-single",
      ["api.key"] = "sample-key",
      accessKeyId = "sample-id",
      ["pass-phrase"] = "sample-phrase",
      client_key = "sample-client",
      bearer = "sample-bearer",
      connectionString = "sample-connection",
      endpoint = "postgres://user:sample-database@localhost/db",
    }
    local config = vim.tbl_extend("force", protected, {
      type = "custom",
      public = "useful-setting",
      routes = { "LANG=en", "https://example.invalid/path/@public?mode=debug#section" },
    })
    package.loaded.dap = {
      session = function()
        return { config = config }
      end,
    }
    for _, raw in ipairs({ false, true }) do
      local path = assert(require("config.diagnostics").dump({ raw = raw }))
      local text = table.concat(vim.fn.readfile(path), "\n")
      assert.matches("useful%-setting", text)
      assert.is_truthy(text:find("LANG=en", 1, true))
      assert.is_truthy(
        text:find("https://example.invalid/path/@public?mode=debug#section", 1, true)
      )
      for marker in vim.inspect(protected):gmatch("sample%-%w+") do
        assert.equals(raw, text:find(marker, 1, true) ~= nil, marker)
      end
    end
  end)

  it("keeps a cyclic DAP section compact and preserves the following section", function()
    local config = layered(true)
    package.loaded.dap = {
      session = function()
        return { config = config }
      end,
    }
    for _, raw in ipairs({ false, true }) do
      local path = assert(require("config.diagnostics").dump({ raw = raw }))
      local text = table.concat(vim.fn.readfile(path), "\n")
      local section = assert(text:match("===== DAP session =====\n(.-)\n\n===== Plugins"))
      assert.is_true(#section < 2048)
      assert.equals(not raw, section:find("<cycle>", 1, true) ~= nil)
    end
  end)

  it("renders shared references compactly and honors the raw command", function()
    local config = layered()
    package.loaded.dap = {
      session = function()
        return { adapter = { token = "synthetic-raw-token" }, config = config }
      end,
    }
    for _, raw in ipairs({ false, true }) do
      vim.cmd(raw and "DiagnosticDump!" or "DiagnosticDump")
      local paths = vim.fn.globpath(dir, "diagnostic_*.txt", false, true)
      assert.equals(1, #paths)
      local text = table.concat(vim.fn.readfile(paths[1]), "\n")
      vim.fn.delete(paths[1])
      local dap_section = assert(text:match("===== DAP session =====\n(.-)\n\n===== Plugins"))
      assert.is_truthy(
        dap_section:find(
          'token = "' .. (raw and "synthetic-raw-token" or "<redacted>") .. '"',
          1,
          true
        )
      )
      assert.is_true(dap_section:match("\nconfig=(.*)$") == vim.inspect(config))
    end
  end)
end)
