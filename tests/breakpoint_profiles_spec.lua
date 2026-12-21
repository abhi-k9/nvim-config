describe("breakpoint profile integration", function()
  it("opens before a file read and clears only the selected collection", function()
    local cwd, root = vim.fn.getcwd(), vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    local select = vim.ui.select
    local prompt, answer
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
      answer("Early startup")
      assert.equals("Early startup", prompt)
      answer("Activate")
      assert.equals("Early startup", api.active_profile())
      assert.equals(1, #signs())
      keys("<leader>dX")
      assert.equals(0, #signs())
      vim.cmd.PBProfileDefault()
      assert.equals(1, #signs())
      vim.cmd.PBProfilePrevious()
      assert.equals(0, #signs())
      vim.cmd.PBProfileDefault()
      keys("<F9>")
      vim.cmd.bwipeout()
    end)
    vim.ui.select = select
    vim.api.nvim_set_current_dir(cwd)
    vim.fn.delete(root, "rf")
    assert(ok, err)
  end)
end)
