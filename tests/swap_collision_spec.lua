local drain = dofile("tests/fixtures/drain.lua")
-- Change the owner inside the actual SwapExists prompt. Both editors use the
-- same disposable file and swap directory, with genuine Neovim headers.
local rpc = dofile("tests/fixtures/embedded.lua")
describe("SwapExists recovery ownership", function()
  local dir, file, editor, swap, confirm, directory

  local previous, buffers

  local function start_writer(line)
    editor = rpc.start({ vim.v.progpath, "--embed", "--headless", "-u", "NONE", "-i", "NONE" })
    return rpc.eval(
      editor,
      [[
      local dir, file, line = ...
      vim.o.directory = dir .. "//"
      vim.cmd.edit({ args = { file } })
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { line })
      vim.cmd.preserve()
      return vim.fn.swapname("%")
    ]],
      dir,
      file,
      line
    )
  end

  before_each(function()
    previous, buffers = vim.api.nvim_get_current_buf(), vim.api.nvim_list_bufs()
    vim.api.nvim_set_current_buf(vim.api.nvim_create_buf(true, false))
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    file = dir .. "/notes.txt"
    vim.fn.writefile({ "on disk" }, file)
    directory, confirm = vim.o.directory, vim.fn.confirm
    vim.o.directory = dir .. "//"
    swap = start_writer("crashed draft")
    rpc.crash(editor)
    editor = nil
  end)

  after_each(function()
    vim.o.directory, vim.fn.confirm = directory, confirm
    rpc.stop(editor)
    editor = nil
    vim.api.nvim_set_current_buf(previous)
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if not vim.tbl_contains(buffers, buf) then vim.api.nvim_buf_delete(buf, { force = true }) end
    end
    vim.fn.delete(dir, "rf")
  end)

  it("leaves the live replacement swap when Delete was confirmed for the crashed editor", function()
    local replacement
    vim.fn.confirm = function()
      assert(vim.uv.fs_rename(swap, swap .. ".saved"))
      replacement = start_writer("new writer draft")
      return 4
    end
    vim.cmd.edit({ args = { file } })
    assert.equals(swap, replacement)
    assert.equals(vim.fn.jobpid(editor.id), vim.fn.swapinfo(swap).pid)
    assert.is_true(vim.bo.readonly)
    assert.same({ "on disk" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
    assert.same({ "on disk" }, vim.fn.readfile(file))
    assert.equals(1, vim.fn.swapinfo(swap .. ".saved").dirty)
  end)

  if vim.fn.has("win32") == 0 then
    it("opens read-only without prompting when the local account is unavailable", function()
      local account = vim.uv.os_get_passwd
      vim.uv.os_get_passwd = function()
        return nil, "no such user"
      end
      local asked = false
      vim.fn.confirm = function()
        asked = true
        return 2
      end
      local ok, err = pcall(vim.cmd.edit, { args = { file } })
      vim.uv.os_get_passwd = account
      assert.is_true(ok, tostring(err))
      assert.is_false(asked)
      assert.is_true(vim.bo.readonly)
      assert.equals(1, vim.fn.swapinfo(swap).dirty)
    end)
  end

  it("retains a crashed draft when recovery is dismissed", function()
    local called = false
    vim.fn.confirm = function()
      called = true
      return 0
    end
    pcall(vim.cmd.edit, { args = { file } })
    assert.is_true(called)
    assert.equals(1, vim.fn.swapinfo(swap).dirty)
    assert.same({ "on disk" }, vim.fn.readfile(file))
    assert.are_not.equal(file, vim.api.nvim_buf_get_name(0))
  end)

  it("recovers the original draft into memory without writing it to disk", function()
    vim.fn.confirm = function()
      return 1
    end
    vim.cmd.edit({ args = { file } })
    assert.same({ "crashed draft" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
    assert.is_true(vim.bo.modified)
    assert.same({ "on disk" }, vim.fn.readfile(file))
  end)

  it("does not offer an unreadable swap from a previous buffer name", function()
    vim.fn.writefile({ "original recovery bytes" }, swap)
    vim.cmd.edit({ args = { file } })
    assert.is_true(vim.bo.readonly)
    vim.cmd.file({ args = { dir .. "/other.txt" } })
    drain()
    vim.fn.confirm = function()
      return 1
    end
    vim.cmd.SwapDelete()
    assert.same({ "original recovery bytes" }, vim.fn.readfile(swap))
  end)

  it("removes the same unreadable swap only while it belongs to this buffer", function()
    vim.fn.writefile({ "original recovery bytes" }, swap)
    vim.cmd.edit({ args = { file } })
    vim.fn.confirm = function()
      return 1
    end
    vim.cmd.SwapDelete()
    assert.is_nil(vim.uv.fs_lstat(swap))
  end)

  it("never offers a different file's readable swap at a remembered path", function()
    vim.fn.writefile({ "original recovery bytes" }, swap)
    vim.cmd.edit({ args = { file } })
    drain()
    file = dir .. "/unrelated.txt"
    vim.fn.writefile({ "other" }, file)
    local other = start_writer("another crashed draft")
    rpc.crash(editor)
    editor = nil
    assert(vim.uv.fs_rename(swap, swap .. ".saved"))
    assert(vim.uv.fs_rename(other, swap))
    local asked = false
    vim.fn.confirm = function()
      asked = true
      return 2
    end
    vim.cmd.SwapDelete()
    assert.is_false(asked)
    assert.equals(1, vim.fn.swapinfo(swap).dirty)
  end)

  it("keeps replacement bytes at a remembered unreadable swap path", function()
    vim.fn.writefile({ "original recovery bytes" }, swap)
    vim.cmd.edit({ args = { file } })
    drain()
    vim.fn.writefile({ "different recovery bytes" }, swap)
    vim.fn.confirm = function()
      return 1
    end
    vim.cmd.SwapDelete()
    assert.same({ "different recovery bytes" }, vim.fn.readfile(swap))
  end)
end)
