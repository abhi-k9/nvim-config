describe("keymap search", function()
  local source, buf, prompt, picker

  before_each(function()
    source = vim.api.nvim_get_current_buf()
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buf)
    require("lazy").load({ plugins = { "telescope.nvim" } })
  end)

  after_each(function()
    if prompt and vim.api.nvim_buf_is_valid(prompt) then
      require("telescope.actions").close(prompt)
    end
    prompt = nil
    vim.api.nvim_set_current_buf(source)
    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  local function open()
    vim.api.nvim_feedkeys(vim.keycode("<leader>fk"), "mx", false)
    prompt = vim.api.nvim_get_current_buf()
    assert.are_not.equal(buf, prompt)
    picker = require("telescope.actions.state").get_current_picker(prompt)
  end

  local function find(query, matches)
    local previous = picker.manager
    picker:set_prompt(query)
    assert.is_true(
      vim.wait(2000, function()
        if not picker.manager or picker.manager == previous then return false end
        for i = 1, picker.manager:num_results() do
          local entry = picker.manager:get_entry(i)
          if matches(entry.value) then
            picker:set_selection(picker:get_row(i))
            return true
          end
        end
      end, 10),
      "Missing search result: " .. query
    )
  end

  it("keeps full descriptions in help and search while which-key shows the compact hint", function()
    local full = "LSP references, definitions and implementations"
    vim.cmd.help("config-keymaps")
    assert.equals("config-keymaps.txt", vim.fn.expand("%:t"))
    vim.cmd.helpclose()
    vim.cmd.ConfigHelp("keymaps")
    local reference = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
    assert.is_truthy(reference:find("[Normal]  <leader>xl  " .. full, 1, true))
    vim.api.nvim_feedkeys("q", "mx", false)
    require("lazy").load({ plugins = { "which-key.nvim" } })
    local desc = vim.fn.maparg("<leader>xl", "n", false, true).desc
    assert.equals("LSP refs / defs / impl", require("which-key.view").replace("desc", desc))
    open()
    find("implementations", function(map)
      return map.desc == full
    end)
  end)

  it("lists each alternate action once and finds its live mapping", function()
    local lines = require("config.keymap_picker").help_lines()
    for _, key in ipairs({ "fvf", "fvg", "fvw", "fD" }) do
      local count = 0
      for _, line in ipairs(lines) do
        if line:find("  <leader>" .. key .. "  ", 1, true) then count = count + 1 end
      end
      assert.equals(1, count, key)
    end
    open()
    find("<leader>fvg", function(map)
      return map.mode == "n" and map.desc == "Live grep (filename first)"
    end)
  end)

  it("includes standalone punctuation and argument hints in the guide index", function()
    local lines = table.concat(require("config.keymap_picker").help_lines(), "\n")
    assert.is_truthy(lines:find("[Guide]  <leader>?  buffer-local keymaps", 1, true))
    assert.is_truthy(lines:find("gza{obj}{char}", 1, true))
  end)

  it("finds terminal, operator, select and language mappings in their own modes", function()
    local calls = 0
    vim.keymap.set("n", "zx", function()
      calls = calls + 1
    end, { buf = buf })
    for _, mode in ipairs({ "o", "s", "l" }) do
      vim.keymap.set(mode, "zx", "<Nop>", { buf = buf, desc = "Fixture " .. mode })
    end
    open()
    find("Exit terminal mode", function(map)
      return map.mode == "t" and map.desc == "Exit terminal mode"
    end)
    for _, mode in ipairs({ "o", "s", "l" }) do
      find("Fixture " .. mode, function(map)
        return map.mode == mode and map.desc == "Fixture " .. mode
      end)
    end
    require("telescope.actions").select_default(prompt)
    vim.api.nvim_feedkeys("", "x", false)
    assert.equals(0, calls)
  end)

  it("finds an executable local binding by leader notation and by the physical key", function()
    local calls = 0
    vim.keymap.set("n", "<leader>z9", function()
      calls = calls + 1
    end, { buf = buf, desc = "Fixture action" })
    open()
    for _, chord in ipairs({ "<Space>z9", "<leader>z9" }) do
      find(chord, function(map)
        return map.desc == "Fixture action"
      end)
    end
    require("telescope.actions").select_default(prompt)
    vim.api.nvim_feedkeys("", "x", false)
    assert.equals(buf, vim.api.nvim_get_current_buf())
    assert.equals(1, calls)
  end)

  it(
    "formats repeated local bindings once per distinct action and refreshes each search",
    function()
      local first = vim.api.nvim_create_buf(true, false)
      local second = vim.api.nvim_create_buf(true, false)
      local key, keytrans, calls = "zxfixture", vim.fn.keytrans, 0
      local ok, err = pcall(function()
        for _, other in ipairs({ first, second }) do
          vim.bo[other].filetype = "keymapfixture"
          vim.keymap.set("n", key, "<Nop>", { buf = other, desc = "Shared fixture" })
        end
        vim.fn.keytrans = function(lhs)
          if lhs == key then calls = calls + 1 end
          return keytrans(lhs)
        end
        local help = require("config.keymap_picker").help_lines
        local initial = table.concat(help(), "\n")
        assert.is_truthy(initial:find("Shared fixture", 1, true))
        assert.equals(1, calls)
        vim.keymap.set("n", key, "<Nop>", { buf = second, desc = "Different fixture" })
        local updated = table.concat(help(), "\n")
        assert.is_truthy(updated:find("Shared fixture", 1, true))
        assert.is_truthy(updated:find("Different fixture", 1, true))
      end)
      vim.fn.keytrans = keytrans
      vim.api.nvim_buf_delete(first, { force = true })
      vim.api.nvim_buf_delete(second, { force = true })
      assert.is_true(ok, tostring(err))
    end
  )

  it("lists local bindings from another loaded buffer without replaying them", function()
    local calls = 0
    local other = vim.api.nvim_create_buf(true, false)
    local function bump()
      calls = calls + 1
    end
    vim.keymap.set("n", "zx", bump, { buf = other, desc = "Hidden panel fixture" })
    vim.keymap.set("n", "zx", bump, { buf = buf, desc = "Current panel fixture" })
    local ok, err = pcall(function()
      open()
      find("Hidden panel fixture", function(map)
        return map.desc == "Hidden panel fixture"
      end)
      require("telescope.actions").select_default(prompt)
      vim.api.nvim_feedkeys("", "x", false)
      assert.equals(0, calls)
      assert.equals(buf, vim.api.nvim_get_current_buf())
    end)
    vim.api.nvim_buf_delete(other, { force = true })
    assert.is_true(ok, tostring(err))
  end)

  it(
    "finds detached and panel shortcuts without replaying their keys in the source buffer",
    function()
      local calls = 0
      vim.keymap.set("n", "<leader>lr", function()
        calls = calls + 1
      end, { buf = buf, desc = "Custom action" })
      open()
      for _, term in ipairs({ "Stage hunk", "Copy absolute path", "Apply replace" }) do
        find(term, function(ref)
          return ref.context and ref.desc:find(term, 1, true)
        end)
      end
      find("Rename symbol", function(ref)
        return ref.keys == "<leader>lr" and ref.context:find("LSP")
      end)
      require("telescope.actions").select_default(prompt)
      vim.api.nvim_feedkeys("", "x", false)
      assert.equals(buf, vim.api.nvim_get_current_buf())
      assert.equals(0, calls)
    end
  )
end)
