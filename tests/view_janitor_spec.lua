describe("view janitor ownership", function()
  local dir, viewdir, buf
  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir .. "/views", "p")
    vim.cmd("enew")
    viewdir = vim.o.viewdir
    vim.o.viewdir = dir .. "/views"
  end)
  after_each(function()
    if buf and vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_delete(buf, { force = true })
    end
    vim.o.viewdir = viewdir
    vim.fn.delete(dir, "rf")
  end)

  -- Each child exits through the real VimLeavePre hook. Count directory
  -- scans separately from deletions so an empty repeat scan also fails.
  local function exit_editor(now, fail_scan)
    return vim.system({
      vim.v.progpath,
      "--headless",
      "-i",
      "NONE",
      "-u",
      "NONE",
      "-c",
      [[lua
        vim.opt.rtp:prepend(vim.fn.getcwd())
        vim.o.viewdir = vim.env.TEST_VIEWS
        local now = tonumber(vim.env.TEST_VIEW_TIME)
        if now then os.time = function() return now end end
        local scan = vim.uv.fs_scandir
        vim.uv.fs_scandir = function(path, ...)
          if path == vim.o.viewdir then
            vim.fn.writefile({ "scan" }, vim.env.TEST_SCAN_LOG, "a")
            if vim.env.TEST_FAIL_SCAN == "1" then return nil end
          end
          return scan(path, ...)
        end
        require("config.autocmds.folds")
      ]],
      "-c",
      "qa",
    }, {
      text = true,
      env = {
        XDG_STATE_HOME = dir .. "/state",
        TEST_VIEWS = vim.o.viewdir,
        TEST_SCAN_LOG = dir .. "/scans",
        TEST_VIEW_TIME = now and tostring(now) or "",
        TEST_FAIL_SCAN = fail_scan and "1" or "0",
      },
    })
  end

  local function completed(process)
    local result = process:wait(10000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, result.stderr)
  end

  it("shares one scan across editor exits and scans again after 24 hours", function()
    local first, second = exit_editor(), exit_editor()
    completed(first)
    completed(second)
    local scans = dir .. "/scans"
    assert.same({ "scan" }, vim.fn.readfile(scans))

    local old = vim.o.viewdir .. "/=+tmp=+expired="
    vim.fn.writefile({ "view" }, old)
    local expired = os.time() - 100 * 86400
    assert(vim.uv.fs_utime(old, expired, expired))
    local markers = vim.fn.glob(dir .. "/state/**/fold-view-cleanup/*/*", false, true)
    assert.equals(1, #markers)
    local last = vim.uv.fs_stat(markers[1]).mtime.sec
    completed(exit_editor(last + 86400 - 1))
    assert.same({ "scan" }, vim.fn.readfile(scans))
    assert.is_not_nil(vim.uv.fs_stat(old))
    completed(exit_editor(last + 86400))
    assert.same({ "scan", "scan" }, vim.fn.readfile(scans))
    assert.is_nil(vim.uv.fs_stat(old))
  end)

  it("retries the next exit if the directory could not be scanned", function()
    completed(exit_editor(nil, true))
    completed(exit_editor())
    assert.same({ "scan", "scan" }, vim.fn.readfile(dir .. "/scans"))
  end)

  local function expired_view(folder)
    local path = folder .. "/=+tmp=+expired="
    vim.fn.writefile({ "old" }, path)
    local old = os.time() - 100 * 86400
    assert(vim.uv.fs_utime(path, old, old))
    return path
  end

  if vim.fn.has("win32") == 0 then
    it("treats a trailing backslash as a literal POSIX directory character", function()
      local sibling = expired_view(vim.o.viewdir)
      vim.o.viewdir = vim.o.viewdir .. "\\"
      vim.fn.mkdir(vim.o.viewdir)
      local target = expired_view(vim.o.viewdir)
      vim.api.nvim_exec_autocmds("VimLeavePre", { group = "user_view_janitor" })
      assert.is_nil(vim.uv.fs_stat(target))
      assert.is_not_nil(vim.uv.fs_stat(sibling))
    end)
  end

  it("keeps a fresh replacement after inspecting an expired view", function()
    local path = expired_view(vim.o.viewdir)
    local stat, replaced = vim.uv.fs_stat, false
    vim.uv.fs_stat = function(name, ...)
      local result = stat(name, ...)
      if name == path and not replaced then
        replaced = true
        vim.fn.writefile({ "new" }, name .. ".new")
        assert(vim.uv.fs_rename(name .. ".new", name))
      end
      return result
    end
    local ok, err =
      pcall(vim.api.nvim_exec_autocmds, "VimLeavePre", { group = "user_view_janitor" })
    vim.uv.fs_stat = stat
    assert(ok, err)
    assert.is_true(replaced)
    assert.same({ "new" }, vim.fn.readfile(path))
  end)

  it("restores a view replaced exactly as cleanup takes ownership", function()
    local path = expired_view(vim.o.viewdir)
    local rename, replaced = vim.uv.fs_rename, false
    vim.uv.fs_rename = function(from, to)
      if from == path then
        replaced = true
        vim.fn.writefile({ "new" }, path .. ".new")
        assert(rename(path .. ".new", path))
      end
      return rename(from, to)
    end
    local ok, err =
      pcall(vim.api.nvim_exec_autocmds, "VimLeavePre", { group = "user_view_janitor" })
    vim.uv.fs_rename = rename
    assert(ok, err)
    assert.is_true(replaced)
    assert.same({ "new" }, vim.fn.readfile(path))
    assert.equals(1, #vim.fn.readdir(vim.o.viewdir))
  end)

  it("removes old encoded views while keeping unrelated files and recent views", function()
    local old = os.time() - 100 * 86400
    local source = dir .. "/source.txt"
    vim.fn.writefile({ "a real file" }, source)
    vim.api.nvim_cmd({ cmd = "edit", args = { source } }, {})
    buf = vim.api.nvim_get_current_buf()
    vim.cmd("mkview")
    vim.cmd("mkview 1")
    local native_views = vim.fn.readdir(vim.o.viewdir)
    assert.are.equal(2, #native_views)
    for _, name in ipairs(vim.list_extend(vim.deepcopy(native_views), { "README.txt", "notes=" })) do
      local path = vim.o.viewdir .. "/" .. name
      vim.fn.writefile({ "fixture" }, path)
      assert(vim.uv.fs_utime(path, old, old))
    end
    local recent = vim.o.viewdir .. "/=+tmp=+recent.txt="
    vim.fn.writefile({ "recent view" }, recent)
    local nested = vim.o.viewdir .. "/=+tmp=+directory="
    vim.fn.mkdir(nested)
    assert(vim.uv.fs_utime(nested, old, old))

    vim.api.nvim_exec_autocmds("VimLeavePre", { group = "user_view_janitor" })

    for _, name in ipairs(native_views) do
      assert.is_nil(vim.uv.fs_stat(vim.o.viewdir .. "/" .. name))
    end
    assert.is_not_nil(vim.uv.fs_stat(vim.o.viewdir .. "/README.txt"))
    assert.is_not_nil(vim.uv.fs_stat(vim.o.viewdir .. "/notes="))
    assert.is_not_nil(vim.uv.fs_stat(recent))
    assert.is_not_nil(vim.uv.fs_stat(nested))
  end)
end)
