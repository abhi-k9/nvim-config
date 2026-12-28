local api = vim.api
local settings = require("config.settings")

local function drain()
  local ready = false
  vim.schedule(function()
    ready = true
  end)
  assert.is_true(vim.wait(2000, function()
    return ready
  end, 1))
end

describe("large-file swap policy", function()
  local dir, file, buf, original, options, warnings, notify
  local function edit(mode, modifier)
    if mode then settings.configure({ big_file = { recovery = mode } }) end
    vim.cmd((modifier or "") .. " edit " .. vim.fn.fnameescape(file))
    buf = api.nvim_get_current_buf()
    assert.is_true(vim.b[buf].big_file)
    drain()
  end

  local function checkpoint()
    drain()
    assert.is_true(vim.b[buf].big_file)
    assert.is_true(vim.bo[buf].modified)
    assert.equals(1, vim.fn.swapinfo(vim.fn.swapname(buf)).dirty)
    assert.same(options.lines, vim.fn.readfile(file))
  end

  before_each(function()
    dir = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(dir, "p")
    file = dir .. "/large.txt"
    original = api.nvim_get_current_buf()
    options = {
      count = vim.o.updatecount,
      directory = vim.o.directory,
      limit = vim.g.big_file_size,
      lines = { "first", string.rep("x", 200), "last" },
    }
    vim.fn.writefile(options.lines, file)
    vim.g.big_file_size, vim.o.directory, vim.o.updatecount = 100, dir .. "//", 200
    buf = api.nvim_create_buf(true, false)
    api.nvim_set_current_buf(buf)
    warnings, notify = {}, vim.notify
    vim.notify = function(message, level)
      if level == vim.log.levels.WARN then warnings[#warnings + 1] = message end
    end
  end)

  after_each(function()
    vim.notify = notify
    settings.reset()
    api.nvim_set_current_buf(original)
    if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    vim.g.big_file_size, vim.o.directory, vim.o.updatecount =
      options.limit, options.directory, options.count
    vim.fn.delete(dir, "rf")
  end)

  it(
    "warns once by default and checkpoints on explicit request without leaving big-file mode",
    function()
      dofile(vim.fn.stdpath("config") .. "/lua/config/autocmds/bigfile.lua")
      edit()
      vim.cmd("normal! Ggg")
      drain()
      assert.same({}, warnings)
      assert.is_false(vim.bo.swapfile)
      vim.cmd("normal! x")
      drain()
      vim.cmd("normal! x")
      drain()
      assert.equals(1, #warnings)
      assert.matches(":BigFileSwap", warnings[1])
      assert.equals("", vim.fn.swapname(buf))
      vim.cmd.BigFileSwap()
      checkpoint()
      assert.equals("manual", vim.wo.foldmethod)
      assert.equals("", vim.bo.syntax)
      assert.is_nil(vim.treesitter.highlighter.active[buf])
    end
  )

  for label, change in pairs({
    insert = function()
      vim.cmd("normal! Iinserted")
    end,
    normal = function()
      vim.cmd("normal! dd")
    end,
    paste = function()
      api.nvim_paste("pasted\ntext", false, -1)
    end,
    substitution = function()
      vim.cmd("1s/first/changed/")
    end,
    API = function()
      api.nvim_buf_set_lines(buf, 0, 1, false, { "changed" })
    end,
  }) do
    it("checkpoints the first " .. label .. " edit, never mere navigation", function()
      edit("on_edit")
      vim.cmd("normal! Ggg")
      drain()
      assert.equals("", vim.fn.swapname(buf))
      change()
      checkpoint()
      assert.same({}, warnings)
    end)
  end

  it("tracks the actual hidden buffer and its new name across deferred activation", function()
    edit("on_edit")
    api.nvim_set_current_buf(original)
    api.nvim_buf_set_lines(buf, 0, 1, false, { "hidden draft" })
    local renamed = dir .. "/renamed.txt"
    api.nvim_buf_set_name(buf, renamed)
    checkpoint()
    assert.equals(renamed, vim.fn.swapinfo(vim.fn.swapname(buf)).fname)
    assert.equals(original, api.nvim_get_current_buf())
    assert.is_nil(vim.uv.fs_stat(renamed))
  end)

  it("rearms after a save before dispatch and returns to read-only costs on reload", function()
    edit("on_edit")
    vim.cmd("normal! x")
    vim.cmd.write()
    options.lines = vim.fn.readfile(file)
    drain()
    assert.equals("", vim.fn.swapname(buf))
    vim.cmd("normal! x")
    checkpoint()
    vim.cmd.write()
    vim.cmd("edit!")
    assert.equals("", vim.fn.swapname(buf))
    vim.cmd("normal! x")
    drain()
    assert.equals(1, vim.fn.swapinfo(vim.fn.swapname(buf)).dirty)
  end)

  it("keeps native recovery from open with always", function()
    edit("always")
    assert.is_true(vim.bo.swapfile)
    assert.is_truthy(vim.uv.fs_stat(vim.fn.swapname(buf)))
    assert.is_false(vim.bo.modified)
  end)

  for _, mode in ipairs({ "always", "on_edit" }) do
    it("respects :noswapfile through a large and small reread under " .. mode, function()
      edit(mode, "noswapfile")
      vim.cmd("edit!")
      vim.cmd("normal! x")
      drain()
      assert.is_false(vim.bo.swapfile)
      assert.matches(":BigFileSwap", warnings[1])
      vim.cmd.write()
      vim.g.big_file_size = 500
      vim.cmd("edit!")
      assert.is_nil(vim.b.big_file)
      assert.is_false(vim.bo.swapfile)
    end)
  end

  it("invalidates a pending checkpoint if the next read is under the limit", function()
    edit("on_edit")
    vim.cmd("normal! x")
    vim.cmd.write()
    vim.fn.writefile({ "smaller" }, file)
    vim.cmd("edit!")
    drain()
    assert.is_nil(vim.b.big_file)
    assert.equals("smaller", vim.fn.getline(1))
    assert.is_true(vim.bo.swapfile)
    assert.same({}, warnings)
  end)

  it("does not change global swap policy to bypass -n", function()
    vim.o.updatecount = 0
    edit("on_edit")
    vim.cmd("normal! x")
    drain()
    assert.matches("updatecount", warnings[1])
    vim.cmd.BigFileSwap()
    assert.equals(0, vim.o.updatecount)
    assert.equals("", vim.fn.swapname(buf))
    assert.is_true(vim.bo.modified)
  end)

  it("protects an unreadable swap that appeared after opening", function()
    local candidate
    api.nvim_create_autocmd("BufReadPre", {
      once = true,
      callback = function(ev)
        candidate = vim.fn.swapname(ev.buf)
      end,
    })
    -- Record the native name before big-file mode releases it.
    dofile(vim.fn.stdpath("config") .. "/lua/config/autocmds/bigfile.lua")
    edit("on_edit")
    assert.not_equals("", candidate)
    vim.fn.writefile({ "unreadable header" }, candidate)
    vim.cmd("normal! x")
    drain()
    assert.matches("Another swap", warnings[1])
    assert.is_true(vim.bo.modified and vim.bo.readonly)
    assert.same({ "unreadable header" }, vim.fn.readfile(candidate))
    assert.equals("", vim.fn.swapname(buf))
  end)

  if vim.fn.has("win32") == 0 then
    it("rejects a displaced swap even when the replacement belongs to this editor", function()
      edit("always")
      vim.cmd("normal! x")
      vim.cmd.preserve()
      drain()
      local swap = vim.fn.swapname(buf)
      local moved = swap .. ".saved"
      local other = dir .. "/other.txt"
      vim.fn.writefile({ "other" }, other)
      local writer = vim.fn.bufadd(other)
      vim.fn.bufload(writer)
      api.nvim_buf_call(writer, function()
        vim.cmd("normal! x")
        vim.cmd.preserve()
      end)
      assert(vim.uv.fs_rename(swap, moved))
      assert(vim.uv.fs_copyfile(vim.fn.swapname(writer), swap))
      api.nvim_buf_delete(writer, { force = true })
      vim.cmd.BigFileSwap()
      local header = vim.fn.swapinfo(swap)
      -- Return the editor's own file before Neovim does its exit cleanup.
      assert(vim.uv.fs_rename(moved, swap))
      assert.equals(vim.fn.getpid(), header.pid)
      assert.matches("other%.txt$", header.fname)
      assert.matches("Another swap", warnings[#warnings] or "")
      assert.is_true(vim.bo.modified and vim.bo.readonly)
      assert.equals("irst", vim.fn.getline(1))
    end)
  end

  it("allows retry after a real directory failure without reloading the draft", function()
    edit("on_edit")
    vim.o.directory = file .. "/impossible//"
    vim.cmd("normal! x")
    drain()
    assert.matches("directory", warnings[1])
    assert.matches(":BigFileSwap", warnings[1])
    assert.equals("", vim.fn.swapname(buf))
    vim.o.directory = dir .. "//"
    vim.cmd.BigFileSwap()
    checkpoint()
    assert.equals("irst", vim.fn.getline(1))
  end)

  it("leaves a buffer converted to a special buffer alone", function()
    edit("on_edit")
    vim.cmd("normal! x")
    vim.bo.buftype = "nofile"
    drain()
    vim.cmd.BigFileSwap()
    assert.is_false(vim.bo.swapfile)
    assert.equals("irst", vim.fn.getline(1))
  end)

  it("never enables swap for a remote rename", function()
    edit("on_edit")
    vim.cmd("normal! x")
    api.nvim_buf_set_name(buf, "scp://example.invalid/secret.txt")
    drain()
    vim.cmd.BigFileSwap()
    assert.is_false(vim.bo.swapfile)
    assert.is_true(vim.bo.modified)
  end)

  it("recovers the exact draft after a competing editor and an abrupt exit", function()
    dofile("tests/fixtures/large_file_recovery.lua")
  end)
end)
