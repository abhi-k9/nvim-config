describe("exact current-file history mappings", function()
  local original, command, notify, buffer, calls, notices, root

  before_each(function()
    require("lazy").load({ plugins = { "diffview-plus.nvim" } })
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    original = vim.api.nvim_get_current_buf()
    buffer = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buffer)
    vim.api.nvim_buf_set_lines(buffer, 0, -1, false, { "one", "two", "three" })
    calls, notices = {}, {}
    command, notify = vim.api.nvim_cmd, vim.notify
    vim.api.nvim_cmd = function(cmd, ...)
      if cmd.cmd ~= "DiffviewFileHistory" then return command(cmd, ...) end
      calls[#calls + 1] = cmd
    end
    vim.notify = function(message)
      notices[#notices + 1] = message
    end
  end)

  after_each(function()
    vim.api.nvim_cmd, vim.notify = command, notify
    vim.cmd.normal({ "\27", bang = true })
    if vim.api.nvim_buf_is_valid(original) then vim.api.nvim_set_current_buf(original) end
    vim.api.nvim_buf_delete(buffer, { force = true })
    vim.fn.delete(root, "rf")
  end)

  it("preserves ordinary backend-neutral current-file and pinned-working-copy commands", function()
    vim.api.nvim_buf_set_name(buffer, root .. "/odd|percent%#quote'.lua")
    local git = require("diffview.vcs.adapters.git").GitAdapter
    local paths = git.get_repo_paths({ "%" })
    assert.same({ vim.api.nvim_buf_get_name(buffer) }, paths)
    vim.cmd.normal(vim.g.mapleader .. "gh")
    vim.cmd.normal(vim.g.mapleader .. "gl")
    assert.same({ "%" }, calls[1].args)
    assert.same({ "--pin-local", "%" }, calls[2].args)
    assert.same({}, notices)
  end)

  it("refuses glob and magic-prefix names before invoking any VCS backend", function()
    for _, name in ipairs({ "file[ab].lua", "file*.lua", "file?.lua", ":(exclude)file.lua" }) do
      vim.api.nvim_buf_set_name(buffer, root .. "/" .. name)
      vim.cmd.normal(vim.g.mapleader .. "gh")
      vim.cmd.normal(vim.g.mapleader .. "gl")
    end
    assert.same({}, calls)
    assert.equals(8, #notices)
    assert.is_truthy(notices[1]:find("cannot preserve this filename literally", 1, true))
  end)

  it("refuses a POSIX backslash filename before the adapter changes its separator", function()
    if vim.fn.has("win32") == 1 then
      pending("POSIX filename semantics")
      return
    end
    vim.api.nvim_buf_set_name(buffer, root .. "/back\\slash.lua")
    for _, key in ipairs({ "gh", "gl", "gd", "gi", "gw", "gH", "gm", "gf" }) do
      vim.cmd.normal(vim.g.mapleader .. key)
      assert.is_truthy(notices[#notices]:find("Use Git directly", 1, true), key)
    end
    assert.same({}, calls)
    assert.equals(8, #notices)
  end)

  it("passes the active visual line range for an ordinary filename", function()
    vim.api.nvim_buf_set_name(buffer, root .. "/ordinary.lua")
    vim.cmd.normal("ggVj" .. vim.g.mapleader .. "gh")
    assert.same({ 1, 2 }, calls[1].range)
    assert.same({}, calls[1].args)
    assert.equals("n", vim.api.nvim_get_mode().mode)
  end)

  it("also guards selected-line history and rejects unnamed or URI buffers", function()
    vim.cmd.normal(vim.g.mapleader .. "gh")
    vim.api.nvim_buf_set_name(buffer, "diffview://revision/file.lua")
    vim.cmd.normal(vim.g.mapleader .. "gh")
    vim.api.nvim_buf_set_name(buffer, root .. "/file[ab].lua")
    vim.cmd.normal("V" .. vim.g.mapleader .. "gh")
    assert.same({}, calls)
    assert.equals(3, #notices)
  end)

  it("leaves repository history and raw Diffview commands available", function()
    vim.cmd.normal(vim.g.mapleader .. "gH")
    assert.equals(1, #calls)
    assert.equals("DiffviewFileHistory", calls[1].cmd)
    assert.same({}, calls[1].args)
    assert.is_nil(calls[1].range)
    assert.equals(2, vim.fn.exists(":DiffviewFileHistory"))
  end)
end)

describe("Git hunk navigation in a diff window", function()
  it("forwards the count in both directions", function()
    vim.cmd("tabnew")
    local ok, err = pcall(function()
      local left = {}
      for row = 1, 40 do
        left[row] = tostring(row)
      end
      vim.api.nvim_buf_set_lines(0, 0, -1, false, left)
      vim.cmd("diffthis")
      vim.cmd("vnew")
      for _, row in ipairs({ 5, 18, 33 }) do
        left[row] = "changed"
      end
      vim.api.nvim_buf_set_lines(0, 0, -1, false, left)
      vim.cmd("diffthis")
      vim.cmd("diffupdate")
      require("lazy").load({ plugins = { "gitsigns.nvim" } })
      dofile("lua/plugins/git.lua")[1].opts.on_attach(vim.api.nvim_get_current_buf())
      vim.cmd("normal 2]h")
      assert.equals(18, vim.fn.line("."))
      vim.cmd("normal ]h")
      vim.cmd("normal 2[h")
      assert.equals(5, vim.fn.line("."))
    end)
    vim.cmd("tabclose!")
    assert.is_true(ok, tostring(err))
  end)
end)

describe("Git hunk mapping lifetime", function()
  it("removes attached mappings on detach and preserves later replacements", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local buf
    local ok, err = pcall(function()
      assert.equals(0, vim.system({ "git", "init", "-q", dir }):wait().code)
      vim.fn.writefile({ "tracked" }, dir .. "/sample.txt")
      assert.equals(0, vim.system({ "git", "-C", dir, "add", "sample.txt" }):wait().code)
      vim.cmd.tabedit(vim.fn.fnameescape(dir .. "/sample.txt"))
      buf = vim.api.nvim_get_current_buf()
      local function mapped(lhs, mode)
        return vim.fn.maparg(lhs, mode, false, true).buffer == 1
      end
      assert.is_true(vim.wait(5000, function()
        return mapped("]h", "n") and (vim.b.gitsigns_status_dict or {}).added ~= nil
      end))
      assert.is_true(mapped("<leader>gs", "x"))
      vim.keymap.set("n", "[h", "<Nop>", { buf = 0, desc = "Replacement" })
      vim.cmd.Gitsigns("detach")
      assert.is_false(mapped("]h", "n"))
      assert.is_false(mapped("<leader>gs", "x"))
      assert.is_false(mapped("ih", "o"))
      assert.equals("Replacement", vim.fn.maparg("[h", "n", false, true).desc)
      local prior = function()
        return "before Git"
      end
      vim.keymap.set("n", "]h", prior, { buf = buf, nowait = true, desc = "Local action" })
      vim.keymap.set("v", "<leader>gs", "gx", { buf = buf, desc = "Visual plus Select" })
      vim.cmd.Gitsigns("attach")
      assert.is_true(vim.wait(5000, function()
        return vim.fn.maparg("]h", "n", false, true).desc == "Git: Next hunk"
      end))
      vim.keymap.set("s", "<leader>gs", "new", { buf = buf })
      vim.cmd.Gitsigns("detach")
      local restored = vim.fn.maparg("]h", "n", false, true)
      assert.equals(prior, restored.callback)
      assert.equals(1, restored.nowait)
      assert.equals("gx", vim.fn.maparg("<leader>gs", "x"))
      assert.equals("new", vim.fn.maparg("<leader>gs", "s"))
    end)
    if buf and vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_delete(buf, { force = true })
    end
    vim.fn.delete(dir, "rf")
    assert.is_true(ok, tostring(err))
  end)
end)
