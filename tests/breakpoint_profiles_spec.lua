describe("breakpoint profile integration", function()
  it("opens before a file read and clears only the selected collection", function()
    local cwd, root = vim.fn.getcwd(), vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    local original_select, notify = vim.ui.select, vim.notify
    local prompt, answer, default_path, named_path
    local function keys(lhs)
      vim.api.nvim_feedkeys(vim.keycode(lhs), "mx", false)
    end
    local ok, err = pcall(function()
      vim.api.nvim_set_current_dir(root)
      vim.ui.select = function(items, opts, cb)
        prompt = opts.prompt
        answer = function(label)
          for _, item in ipairs(items) do
            if (opts.format_item and opts.format_item(item) or item) == label then
              return cb(item)
            end
          end
          error("Missing choice: " .. label)
        end
      end
      keys("<leader>ds")
      assert.equals("Breakpoint profiles", prompt)
      local api = require("persistent-breakpoints.api")
      default_path = select(2, api.snapshot())
      local path = root .. "/sample.txt"
      vim.fn.writefile({ "a", "b" }, path)
      vim.cmd.edit(vim.fn.fnameescape(path))
      local function signs()
        return require("dap.breakpoints").get()[vim.api.nvim_get_current_buf()] or {}
      end
      keys("<F9>")
      assert.equals(1, #signs())
      vim.cmd("PBProfileSaveAs Early startup")
      assert.equals("Default", api.active_profile())
      keys("<leader>ds")
      answer("Early startup (inactive)")
      assert.equals("Early startup", prompt)
      answer("Activate")
      assert.equals("Early startup", api.active_profile())
      local workspace = require("config.workspace")
      local function report()
        return table.concat(workspace.lines(workspace.snapshot()), "\n")
      end
      assert.matches("Breakpoint profile: Early startup", report())
      named_path = select(2, api.snapshot())
      assert.equals(1, #signs())

      -- The profile list also covers unopened files. The DAP sign list
      -- loses this buffer when it is wiped.
      local other = root .. "/unloaded.txt"
      vim.fn.writefile({ "other" }, other)
      vim.cmd.edit(vim.fn.fnameescape(other))
      keys("<leader>db")
      vim.cmd.bwipeout()
      assert.equals(0, vim.fn.bufloaded(other))
      keys("<leader>dq")
      local list = vim.fn.getqflist()
      vim.cmd.cclose()
      assert.equals(2, #list)
      assert.matches("%[unloaded%]", list[2].text)
      assert.equals(0, vim.fn.bufloaded(other))

      local messages = {}
      vim.notify = function(msg)
        messages[#messages + 1] = msg
      end
      keys("<leader>dX")
      assert.matches('All breakpoints cleared in profile "Early startup"', table.concat(messages))
      assert.equals(0, #signs())
      assert.same({}, api.snapshot())
      keys("<leader>dD")
      assert.equals("Default", api.active_profile())
      assert.equals(1, #signs())
      assert.matches("Breakpoint profile: Default", report())
      keys("<leader>dS")
      assert.equals("Early startup", api.active_profile())
      assert.equals(0, #signs())
      keys("<leader>dS")
      assert.equals("Default", api.active_profile())
      assert.equals(1, #signs())
      keys("<F9>")
      vim.cmd.bwipeout()
    end)
    vim.ui.select, vim.notify = original_select, notify
    vim.api.nvim_set_current_dir(cwd)
    if named_path then vim.fn.delete(named_path) end
    if default_path then
      vim.fn.delete(default_path .. ".profiles.json")
      vim.fn.delete(default_path)
    end
    vim.fn.delete(root, "rf")
    assert(ok, err)
  end)
end)
