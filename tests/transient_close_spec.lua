local api = vim.api
local function press_q()
  api.nvim_feedkeys("q", "mx", false)
end

describe("transient window q", function()
  local original, notify
  before_each(function()
    original, notify = api.nvim_get_current_buf(), vim.notify
  end)
  after_each(function()
    vim.notify = notify
    vim.cmd("silent! only!")
    api.nvim_set_current_buf(original)
    for _, buf in ipairs(api.nvim_list_bufs()) do
      if buf ~= original and api.nvim_buf_is_valid(buf) then
        api.nvim_buf_delete(buf, { force = true })
      end
    end
  end)

  it("returns from :help options | :only to the modified editing buffer", function()
    local draft = api.nvim_create_buf(true, false)
    api.nvim_set_current_buf(draft)
    api.nvim_buf_set_lines(draft, 0, -1, false, { "unsaved draft" })
    vim.cmd.help("options")
    vim.cmd.only()
    assert.equals("help", vim.bo.buftype)
    press_q()
    assert.equals(draft, api.nvim_get_current_buf())
    assert.equals("unsaved draft", api.nvim_get_current_line())
    assert.is_true(vim.bo.modified)
  end)

  it("keeps a modified transient buffer visible and explains how to leave", function()
    local draft = api.nvim_create_buf(true, false)
    api.nvim_set_current_buf(draft)
    vim.bo.filetype = "PlenaryTestPopup"
    api.nvim_buf_set_lines(draft, 0, -1, false, { "pending changes" })
    local warning
    vim.notify = function(msg)
      warning = msg
    end
    press_q()
    assert.equals(draft, api.nvim_get_current_buf())
    assert.equals("pending changes", api.nvim_get_current_line())
    assert.matches("Save", warning)
  end)

  it("uses a new editing buffer if the alternate is unavailable", function()
    vim.cmd.help("options")
    vim.cmd.only()
    local help = api.nvim_get_current_buf()
    vim.bo[original].buflisted = false
    press_q()
    vim.bo[original].buflisted = true
    assert.are_not.equal(help, api.nvim_get_current_buf())
    assert.equals("", vim.bo.buftype)
    assert.is_true(vim.bo.modifiable)
  end)

  it("leaves existing local q callbacks and commit macro keys alone", function()
    local buf = api.nvim_create_buf(true, false)
    api.nvim_set_current_buf(buf)
    for _, ft in ipairs({ "gitcommit", "gitrebase" }) do
      vim.bo.filetype = ft
      assert.equals("", vim.fn.maparg("q", "n"))
    end
    local calls = 0
    vim.keymap.set("n", "q", function()
      calls = calls + 1
    end, { buf = buf, desc = "Plugin dismiss" })
    vim.bo.filetype = "PlenaryTestPopup"
    press_q()
    assert.equals(1, calls)
    assert.equals("Plugin dismiss", vim.fn.maparg("q", "n", false, true).desc)
  end)

  it("releases only its own q when a transient filetype changes", function()
    local buf = api.nvim_create_buf(true, false)
    api.nvim_set_current_buf(buf)
    vim.bo.filetype = "PlenaryTestPopup"
    assert.equals("Close window", vim.fn.maparg("q", "n", false, true).desc)
    vim.bo.filetype = "gitcommit"
    assert.equals("", vim.fn.maparg("q", "n"))
    vim.bo.filetype = "PlenaryTestPopup"
    vim.keymap.set("n", "q", "<Nop>", { buf = buf, desc = "Other owner" })
    vim.bo.filetype = "lua"
    assert.equals("Other owner", vim.fn.maparg("q", "n", false, true).desc)
  end)

  it("keeps a later q mapping that reuses the dismiss callback", function()
    local buf = api.nvim_create_buf(true, false)
    api.nvim_set_current_buf(buf)
    vim.bo.filetype = "PlenaryTestPopup"
    local dismiss = vim.fn.maparg("q", "n", false, true).callback
    vim.keymap.set("n", "q", dismiss, { buf = buf, desc = "My dismiss" })
    vim.bo.filetype = "text"
    assert.equals("My dismiss", vim.fn.maparg("q", "n", false, true).desc)
  end)

  it("retains native checkhealth cancellation and normal split closing", function()
    vim.cmd.help("options")
    press_q()
    assert.equals(original, api.nvim_get_current_buf())
    vim.cmd.checkhealth("vim.lsp")
    assert.is_true(vim.wait(3000, function()
      return vim.bo.filetype == "checkhealth"
    end))
    local mapping = vim.fn.maparg("q", "n", false, true)
    assert.is_function(mapping.callback)
    assert.is_truthy(debug.getinfo(mapping.callback, "S").source:match("vim[/\\]health.lua$"))
    press_q()
    assert.equals(original, api.nvim_get_current_buf())
  end)
end)
