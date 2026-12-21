-- Let AutoSession restore the actual cwd and buffers, including its post-restore
-- hooks. Clearing signs after a failed restore must never clear the old store.
describe("saved breakpoints across workspace restores", function()
  it("protects the previous project until a damaged destination is repaired", function()
    local session, config = require("auto-session"), require("auto-session.config")
    local old_root, previous, autosave = config.root_dir, vim.v.this_session, config.auto_save
    local cwd, root = vim.fn.getcwd(), vim.fn.tempname()
    vim.fn.mkdir(root .. "/A", "p")
    vim.fn.mkdir(root .. "/B", "p")
    root = vim.fs.normalize(vim.uv.fs_realpath(root))
    local a, b = root .. "/A", root .. "/B"
    local one, two = a .. "/one.lua", b .. "/two.lua"
    vim.fn.writefile({ "one", "two" }, one)
    vim.fn.writefile({ "one", "two" }, two)
    local dir = vim.fn.stdpath("data") .. "/nvim_checkpoints"
    local source = dir .. "/v1-" .. vim.fn.sha256(a) .. ".json"
    local dest = dir .. "/v1-" .. vim.fn.sha256(b) .. ".json"
    local notify, messages = vim.notify, {}
    local function press(keys)
      vim.api.nvim_feedkeys(vim.keycode(keys), "xt", false)
    end
    local function collect(message)
      messages[#messages + 1] = tostring(message)
    end
    local ok, err = xpcall(function()
      config.root_dir, config.auto_save = root .. "/sessions/", false
      vim.cmd.cd(b)
      vim.cmd.edit(two)
      assert.is_true(session.save_session("Destination"))
      vim.cmd.cd(a)
      vim.cmd.edit(one)
      press("<F9>")
      local original = vim.fn.readblob(source)
      local api = require("persistent-breakpoints.api")
      local saved = api.snapshot()
      assert.same({ { line = 1 } }, saved[one])
      vim.fn.writefile({ "{broken" }, dest)

      vim.notify = collect
      assert.is_true(session.restore_session("Destination"))
      assert.equals(b, vim.fn.getcwd())
      assert.equals(two, vim.api.nvim_buf_get_name(0))
      press("<F9>")
      press(vim.g.mapleader .. "db")
      press(vim.g.mapleader .. "dX")
      assert.is_nil(table.concat(messages):find("All breakpoints cleared", 1, true))
      assert.is_truthy(table.concat(messages):find("PBExport", 1, true))
      assert.same(original, vim.fn.readblob(source))
      assert.same({ "{broken" }, vim.fn.readfile(dest))
      -- Quickfix and export must still refer to A after the failed restore.
      press(vim.g.mapleader .. "dq")
      local list = vim.fn.getqflist()
      vim.cmd.cclose()
      assert.equals(1, #list)
      assert.equals(one, vim.api.nvim_buf_get_name(list[1].bufnr))
      vim.cmd("PBExport recovery.json")
      assert.same(saved, vim.json.decode(vim.fn.readfile("recovery.json")[1]))

      vim.fn.writefile({ vim.json.encode({ version = 1, root = b, breakpoints = {} }) }, dest)
      assert.is_true(api.load_breakpoints())
      press(vim.g.mapleader .. "db")
      assert.same({ { line = 1 } }, vim.json.decode(vim.fn.readfile(dest)[1]).breakpoints[two])
      press(vim.g.mapleader .. "dX")
      assert.is_truthy(table.concat(messages):find("All breakpoints cleared", 1, true))
      assert.same({}, vim.json.decode(vim.fn.readfile(dest)[1]).breakpoints)
      assert.same(original, vim.fn.readblob(source))
    end, debug.traceback)
    vim.notify = notify
    config.root_dir, vim.v.this_session, config.auto_save = old_root, previous, autosave
    vim.api.nvim_set_current_dir(cwd)
    vim.fn.delete(source)
    vim.fn.delete(dest)
    vim.fn.delete(root, "rf")
    assert(ok, err)
  end)
end)
