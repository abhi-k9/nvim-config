describe("session filetype rescue", function()
  local buffers = {}
  after_each(function()
    for _, buf in ipairs(buffers) do
      if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_delete(buf, { force = true }) end
    end
    buffers = {}
  end)

  local function buffer(name, special)
    local buf = vim.api.nvim_create_buf(false, special)
    buffers[#buffers + 1] = buf
    vim.api.nvim_buf_set_name(buf, name)
    return buf
  end

  it("does not run filetype plugins on special or URI buffers", function()
    local special = buffer("plugin://special.lua", true)
    local virtual = buffer("plugin://virtual.lua", false)
    vim.api.nvim_exec_autocmds("SessionLoadPost", { group = "user_filetype_session_restore" })
    vim.wait(20)
    assert.are.equal("", vim.bo[special].filetype)
    assert.are.equal("", vim.bo[virtual].filetype)
    assert.is_nil(vim.treesitter.highlighter.active[special])
    assert.is_nil(vim.treesitter.highlighter.active[virtual])
  end)

  it("still detects a loaded ordinary file buffer", function()
    local ordinary = buffer(vim.fn.tempname() .. ".lua", false)
    vim.api.nvim_exec_autocmds("SessionLoadPost", { group = "user_filetype_session_restore" })
    vim.wait(20)
    assert.are.equal("lua", vim.bo[ordinary].filetype)
  end)

  it("scans once per restore even when the session notifies every loaded buffer", function()
    local a = buffer(vim.fn.tempname() .. ".lua", false)
    local b = buffer(vim.fn.tempname() .. ".lua", false)
    local list, scans = vim.api.nvim_list_bufs, 0
    local group = "user_filetype_session_restore"
    local function restore()
      local drained = false
      vim.cmd("doautoall <nomodeline> " .. group .. " SessionLoadPost")
      vim.schedule(function()
        drained = true
      end)
      assert.is_true(vim.wait(1000, function()
        return drained
      end))
    end
    vim.api.nvim_list_bufs = function()
      scans = scans + 1
      return list()
    end
    local ok, err = pcall(function()
      restore()
      assert.equals(1, scans)
      assert.equals("lua", vim.bo[a].filetype)
      assert.equals("lua", vim.bo[b].filetype)
      restore()
      assert.equals(2, scans)
    end)
    vim.api.nvim_list_bufs = list
    assert.is_true(ok, tostring(err))
  end)
end)
