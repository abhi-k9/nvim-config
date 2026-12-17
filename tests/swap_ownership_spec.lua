-- The Plenary host runs on Linux. Native Windows uses handle disposition
-- instead of staging. Its writer regression lives in fixtures/swap_ownership.
if vim.fn.has("win32") == 1 then return end
local owner = require("config.swap_ownership")
local uv = vim.uv
local dir, path, stage, held

local function remove()
  return owner.remove(path, assert(uv.fs_lstat(path)), vim.fn.swapinfo(path))
end

describe("exclusive swap cleanup", function()
  before_each(function()
    dir = vim.fn.tempname()
    assert(uv.fs_mkdir(dir, 448))
    path = dir .. "/sample.swp"
    stage = dir .. "/.nvim-swap-" .. vim.fn.sha256("sample.swp"):sub(1, 16)
    held = stage .. "/sample.swp"
    vim.fn.writefile({ "approved" }, path)
  end)

  after_each(function()
    vim.fn.delete(dir, "rf")
  end)

  it("refuses an unsupported exchange without renaming or unlinking the original", function()
    local exchange = owner.exchange
    owner.exchange = function()
      return nil, "unsupported filesystem"
    end
    local ok, err = remove()
    owner.exchange = exchange
    assert.is_falsy(ok)
    assert.matches("unsupported", err)
    assert.same({ "approved" }, vim.fn.readfile(path))
    assert.is_nil(uv.fs_lstat(stage))
  end)

  it("keeps stale workspaces even when another cleanup was approved", function()
    assert(uv.fs_mkdir(stage, 448))
    vim.fn.writefile({ "previous draft" }, held)
    assert(uv.fs_utime(stage, 1, 1))
    assert.is_falsy(remove())
    assert.same({ "approved" }, vim.fn.readfile(path))
    assert.same({ "previous draft" }, vim.fn.readfile(held))
  end)

  it("does not touch an approved file in a read-only directory", function()
    if uv.getuid() == 0 then return pending("root bypasses directory write permissions") end
    assert(uv.fs_chmod(dir, 320))
    local ok = remove()
    assert(uv.fs_chmod(dir, 448))
    assert.is_falsy(ok)
    assert.same({ "approved" }, vim.fn.readfile(path))
  end)

  it("excludes an independent cleaner while the first one owns the workspace", function()
    local exchange, result = owner.exchange
    owner.exchange = function(...)
      result = vim
        .system({ vim.v.progpath, "--headless", "-u", "NONE", "-i", "NONE", "-l", "-", path }, {
          stdin = [[
        vim.opt.rtp:prepend(vim.fn.getcwd())
        local path = arg[1]
        local ok, err = require("config.swap_ownership").remove(path, vim.uv.fs_lstat(path), vim.fn.swapinfo(path))
        assert(not ok and err:find("EEXIST", 1, true), err)
      ]],
        })
        :wait(5000)
      return exchange(...)
    end
    local ok, err = remove()
    owner.exchange = exchange
    assert.is_true(ok, err)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, result.stderr)
    assert.is_nil(uv.fs_lstat(path))
    assert.is_nil(uv.fs_lstat(stage))
  end)

  -- Stop a separate process just after each successful filesystem mutation.
  -- The two branches share steps 1-3 (mkdir, mkdir, exchange). Deletion
  -- releases the guard, unlinks the private file and retires the workspace.
  -- Rollback exchanges back, removes the private guard and retires the workspace.
  for _, action in ipairs({ "delete", "restore" }) do
    it("survives SIGKILL at every " .. action .. " transition", function()
      for step = 1, 6 do
        local result = vim
          .system({
            vim.v.progpath,
            "--headless",
            "-u",
            "NONE",
            "-i",
            "NONE",
            "-l",
            "-",
            path,
            action,
            tostring(step),
          }, {
            stdin = [[
          vim.opt.rtp:prepend(vim.fn.getcwd())
          local owner, uv = require("config.swap_ownership"), vim.uv
          local path, action, stop = arg[1], arg[2], tonumber(arg[3])
          local n = 0
          local function intercept(t, key)
            local call = t[key]
            t[key] = function(...)
              if n == 2 and action == "restore" then
                vim.fn.writefile({ "replacement" }, path .. ".new")
                assert(uv.fs_rename(path .. ".new", path))
              end
              assert(call(...))
              n = n + 1
              if n == stop then uv.kill(uv.os_getpid(), 9) end
              return true
            end
          end
          intercept(uv, "fs_mkdir")
          intercept(uv, "fs_rmdir")
          intercept(uv, "fs_unlink")
          intercept(owner, "exchange")
          owner.remove(path, uv.fs_lstat(path), vim.fn.swapinfo(path))
          error("missed interruption")
        ]],
          })
          :wait(5000)
        assert.equals(9, result.signal, result.stderr)
        local restored = action == "restore"
        local acquired = step == 3 or step == 4 and not restored
        if restored and step >= 3 then
          assert.same({ "replacement" }, vim.fn.readfile(acquired and held or path))
        elseif step < 5 then
          assert.same({ "approved" }, vim.fn.readfile(acquired and held or path))
        else
          assert.is_nil(uv.fs_lstat(path))
          assert.is_nil(uv.fs_lstat(held))
        end
        if step == 3 then assert.equals("directory", uv.fs_lstat(path).type) end
        assert.equals(step < 6, uv.fs_lstat(stage) ~= nil)
        vim.fn.delete(stage, "rf")
        vim.fn.delete(path, "rf")
        vim.fn.writefile({ "approved" }, path)
      end
    end)
  end
end)
