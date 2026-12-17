describe("swap directory option decoding", function()
  local swap = require("config.autocmds.swap")
  local root, current, original_directory, original_confirm, original_notify
  local created, previous_env, original_scandir

  before_each(function()
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    current = vim.api.nvim_get_current_buf()
    original_directory, original_confirm = vim.o.directory, vim.fn.confirm
    original_notify = vim.notify
    previous_env, original_scandir = vim.env.NVIM_SWAP_LITERAL, vim.uv.fs_scandir
    created = {}
    vim.fn.confirm = function()
      return 1
    end
    vim.notify = function() end
  end)

  after_each(function()
    vim.o.directory, vim.fn.confirm = original_directory, original_confirm
    vim.env.NVIM_SWAP_LITERAL, vim.uv.fs_scandir = previous_env, original_scandir
    vim.notify = original_notify
    if vim.api.nvim_buf_is_valid(current) then vim.api.nvim_set_current_buf(current) end
    for _, buf in ipairs(created) do
      if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_delete(buf, { force = true }) end
    end
    vim.fn.delete(root, "rf")
  end)

  local function normalized(path)
    return (vim.fs.normalize(path):gsub("[/\\]+$", ""))
  end

  local function directories(value)
    vim.o.directory = value
    local _, dirs = swap.inventory()
    return dirs
  end

  -- Produce a genuine leftover with this version of Neovim rather than
  -- inventing a header. SIGKILL targets only this fixture's own process;
  -- normal exit would remove the swap that the discovery test needs.
  local function native_leftover(directory)
    vim.fn.mkdir(directory, "p")
    local file, ready, fixture = root .. "/file.txt", root .. "/ready", root .. "/fixture.lua"
    local option = directory:gsub(",", "\\,") .. "//"
    vim.fn.writefile({ "on disk" }, file)
    vim.fn.writefile({
      ("vim.o.directory = %q"):format(option),
      "vim.o.updatecount = 1", -- -l otherwise disables swap creation
      ("vim.cmd.edit({ args = { %q } })"):format(file),
      "vim.cmd.preserve()",
      ("vim.fn.writefile({ vim.fn.swapname('%%') }, %q)"):format(ready),
      "vim.uv.kill(vim.fn.getpid(), 9)",
    }, fixture)
    local result = vim
      .system({ vim.v.progpath, "--headless", "-u", "NONE", "-i", "NONE", "-l", fixture })
      :wait(10000)
    assert.is_true(
      result.signal == 9 or (vim.fn.has("win32") == 1 and result.code ~= 0 and result.code ~= 124),
      vim.inspect(result)
    )
    assert.equals(1, vim.fn.filereadable(ready), result.stderr)
    local path = vim.fn.readfile(ready)[1]
    assert.is_not_nil(vim.uv.fs_stat(path))
    assert.equals(0, vim.fn.swapinfo(path).pid)
    vim.o.directory = option
    return path, file
  end

  if vim.fn.has("win32") == 0 then
    it("uses the filesystem parent for inventory and explicit deletion through a link", function()
      local project, target = root .. "/project", root .. "/target"
      vim.fn.mkdir(project, "p")
      vim.fn.mkdir(target .. "/child", "p")
      assert(vim.uv.fs_symlink(target .. "/child", project .. "/link"))
      local path = native_leftover(target)
      local name = vim.fs.basename(path)
      local other = project .. "/" .. name
      assert(vim.uv.fs_copyfile(path, other))
      local via = project .. "/link/../"
      vim.o.directory = via .. "/"
      local inventory = swap.inventory()
      assert.equals(1, #inventory)
      assert.equals(vim.uv.fs_realpath(path), vim.uv.fs_realpath(inventory[1].swap))
      local message
      vim.fn.confirm = function(prompt)
        message = prompt
        return 1
      end
      vim.cmd("SwapDelete " .. via .. name)
      assert.equals(1, vim.fn.filereadable(other))
      assert.equals(0, vim.fn.filereadable(path))
      assert.is_truthy(message:find("Original file: " .. vim.fn.swapinfo(other).fname, 1, true))
      -- A nonexistent parent and a final symlink must both fail closed.
      message = nil
      vim.cmd("SwapDelete! " .. project .. "/missing/../" .. name)
      assert(vim.uv.fs_symlink(other, path))
      vim.cmd("SwapDelete! " .. via .. name)
      assert.is_nil(message)
      assert.equals("link", vim.uv.fs_lstat(path).type)
      assert.equals(1, vim.fn.filereadable(other))
    end)
  end

  it("scans literal option paths once even when they contain another variable", function()
    local literal, other = root .. "/$NVIM_SWAP_LITERAL", root .. "/other"
    for _, path in ipairs({ literal, other }) do
      vim.fn.mkdir(path, "p")
      vim.fn.writefile({}, path .. "/example.swp")
    end
    vim.env.NVIM_SWAP_LITERAL = "other"
    local old = vim.env.NVIM_SWAP_ROOT
    vim.env.NVIM_SWAP_ROOT = literal
    vim.o.directory = "$NVIM_SWAP_ROOT//"
    vim.env.NVIM_SWAP_ROOT = old
    local list, dirs = swap.inventory()
    local stored = vim.fs.normalize(literal, { plain = true })
    assert.same({ stored }, dirs)
    assert.equals(1, #list)
    assert.equals(stored .. "/example.swp", list[1].swap)
  end)

  it("discovers a native swap created in a directory containing a comma", function()
    local directory = root .. "/comma,dir"
    local path = native_leftover(directory)
    local list, dirs = swap.inventory()
    assert.same({ normalized(directory) }, dirs)
    assert.equals(1, #list)
    assert.equals(normalized(path), normalized(list[1].swap))
    assert.equals("clean", list[1].kind)
  end)

  it("finds that leftover for no-argument SwapDelete without relying on swapname", function()
    local path, file = native_leftover(root .. "/comma,dir")
    local buf = vim.api.nvim_create_buf(true, false)
    created[#created + 1] = buf
    vim.bo[buf].swapfile = false
    vim.api.nvim_buf_set_name(buf, file)
    vim.api.nvim_set_current_buf(buf)
    assert.equals("", vim.fn.swapname("%"))
    vim.cmd("SwapDelete")
    assert.is_nil(vim.uv.fs_stat(path))
  end)

  it("keeps the buffer directory literal when looking for file-relative swaps", function()
    vim.env.NVIM_SWAP_LITERAL = "expanded"
    local parent = vim.fs.normalize(root, { plain = true }) .. "/$NVIM_SWAP_LITERAL"
    vim.fn.mkdir(parent, "p")
    local buf = vim.api.nvim_create_buf(true, false)
    created[#created + 1] = buf
    vim.bo[buf].swapfile = false
    vim.api.nvim_buf_set_name(buf, parent .. "/file.txt")
    local scanned = {}
    vim.uv.fs_scandir = function(path)
      scanned[#scanned + 1] = path
    end
    vim.o.directory = ".,./sub"
    vim.api.nvim_buf_call(buf, function()
      vim.cmd.SwapDelete()
    end)
    assert.same({ parent, parent .. "/sub" }, scanned)
  end)

  it("also discovers native swaps with a backslash immediately before the comma", function()
    local directory = root .. "/back\\,slash"
    local path = native_leftover(directory)
    local list, dirs = swap.inventory()
    assert.same({ normalized(directory) }, dirs)
    assert.equals(1, #list)
    assert.equals(normalized(path), normalized(list[1].swap))
  end)

  it("preserves drive and UNC backslashes and ignores spaces after separators", function()
    assert.same({
      normalized([[C:\Users\alice\swap//]]),
      normalized([[\\server\share\swap//]]),
    }, directories([[C:\Users\alice\swap//,   \\server\share\swap//]]))
  end)

  it("quotes a comma after either an odd or even run of backslashes", function()
    for count = 1, 4 do
      local prefix = root .. "/name"
      local value = prefix .. string.rep("\\", count) .. ",part//"
      local decoded = prefix .. string.rep("\\", count - 1) .. ",part"
      assert.same({ normalized(decoded) }, directories(value))
    end
  end)

  it("preserves ordinary and space-adjacent backslashes in the stored value", function()
    assert.same({
      normalized([[C:\space dir\swap]]),
      normalized([[\ leading space]]),
    }, directories([[C:\space dir\swap//,\ leading space//]]))
  end)

  it("retains native current-directory entries but treats an empty option as disabled", function()
    assert.same({}, directories(""))
    assert.same(
      { normalized(vim.fn.getcwd()), normalized(root .. "/other") },
      directories("," .. root .. "/other//")
    )
    assert.same({ normalized(root .. "/other") }, directories(root .. "/other//,"))
  end)
end)
