describe("which-key popup labels", function()
  it("fits two columns without shortening searchable mapping descriptions", function()
    require("lazy").load({ plugins = { "which-key.nvim" } })
    local state = require("which-key.state")
    local getchar, lines, columns = state.getchar, vim.o.lines, vim.o.columns
    local popup
    -- Render while the real prefix is active, without waiting for terminal input.
    state.getchar = function()
      require("which-key.view").show()
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        if vim.api.nvim_win_get_config(win).relative ~= "" then
          local buf = vim.api.nvim_win_get_buf(win)
          if vim.api.nvim_buf_line_count(buf) > 1 then
            popup = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
          end
        end
      end
      return true, vim.keycode("<Esc>")
    end
    local ok, err = pcall(function()
      vim.o.lines, vim.o.columns = 44, 100
      for key, labels in pairs({
        dE = { "Exception filters", "Exception breakpoints (toggle filters)" },
        cI = { "Inspect another source file", "Inspect another source file" },
        ci = { "Inspect compile commands", "Inspect compile commands" },
        ds = { "Breakpoint profiles", "Select or manage breakpoint profiles" },
        dS = { "Prev breakpoint profile", "Use previous breakpoint profile" },
        dD = { "Default profile", "Use Default breakpoint profile" },
        dq = { "Saved breakpoints", "List saved breakpoints in the active profile" },
        dx = { "List live breakpoints", "List live breakpoints" },
        dX = { "Clear profile breakpoints", "Clear breakpoints in the active profile" },
        dU = { "Auto-close DAP UI", "Toggle DAP UI auto-close on exit" },
        lv = { "Diagnostic text / lines", "Toggle diagnostic virtual text / lines" },
        wb = { "Toggle overview scrollbar", "Toggle overview scrollbar" },
        gi = { "Review staged vs HEAD", "Review staged vs HEAD" },
        gf = { "Compare file with revision", "Compare file with revision" },
        gm = { "Review HEAD from merge base", "Review HEAD from merge base" },
        fD = { "Diagnostics (current buffer)", "Diagnostics (current buffer)" },
        fvw = { "Grep cursor word", "Grep word under cursor (filename first)" },
        fk = { "Search keymaps", "Search keymaps by key or action" },
        xf = { "Filter Trouble diagnostics", "Filter Trouble diagnostics" },
        xh = { "Quickfix history", "Quickfix history" },
        gy = { "Copy Git permalink", "Copy Git permalink" },
      }) do
        popup = nil
        require("which-key").show({ mode = "n", keys = "<leader>" .. key:sub(1, -2) })
        assert.is_truthy(popup and popup:find(labels[1], 1, true), key)
        assert.is_nil(popup:find("…", 1, true), key)
        assert.equals(labels[2], vim.fn.maparg("<leader>" .. key, "n", false, true).desc)
      end
    end)
    state.getchar, vim.o.lines, vim.o.columns = getchar, lines, columns
    if not ok then error(err) end
  end)
end)
