local settings = require("config.settings")

describe("opt-in format on save", function()
  local buf, current, global, notify, notices, calls, saved, opts, before, after
  local function write()
    vim.api.nvim_exec_autocmds("BufWritePre", { group = "user_format_on_save", buf = buf })
  end

  before_each(function()
    settings.reset()
    current, global, notify = vim.api.nvim_get_current_buf(), vim.g.disable_autoformat, vim.notify
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buf)
    vim.g.disable_autoformat = nil
    calls, notices = {}, {}
    vim.notify = function(message)
      notices[#notices + 1] = message
    end
    local plugin = require("lazy.core.config").plugins["conform.nvim"]
    opts = require("lazy.core.plugin").values(plugin, "opts", false)
    before, after = opts.format_on_save, opts.format_after_save
    saved = package.loaded.conform
    package.loaded.conform = {
      format = function(request)
        calls[#calls + 1] = request
      end,
    }
  end)

  after_each(function()
    settings.reset()
    opts.format_on_save, opts.format_after_save = before, after
    package.loaded.conform, vim.notify, vim.g.disable_autoformat = saved, notify, global
    vim.api.nvim_set_current_buf(current)
    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  it("explains the opt-in instead of announcing a nonexistent handler", function()
    vim.cmd.FormatToggle()
    vim.cmd.FormatToggle()
    assert.is_truthy(notices[#notices]:find("editing.format_on_save = true", 1, true))
    write()
    settings.configure({ editing = { format_on_save = "true" } })
    write()
    assert.same({}, calls)
  end)

  it("honors both pauses and reads the project setting at the first write", function()
    write()
    settings.for_project(vim.fn.getcwd(-1, -1), { editing = { format_on_save = true } })
    write()
    assert.same({ { bufnr = buf, async = false, timeout_ms = 500 } }, calls)
    vim.cmd.FormatToggle()
    write()
    vim.cmd("FormatToggle!")
    vim.cmd.FormatToggle()
    assert.is_truthy(notices[#notices]:find("paused (global)", 1, true))
    write()
    assert.equals(1, #calls)
    vim.cmd("FormatToggle!")
    write()
    assert.equals(2, #calls)
  end)

  it("uses the event buffer and skips protected or virtual files", function()
    settings.configure({ editing = { format_on_save = true } })
    vim.api.nvim_set_current_buf(current)
    vim.b[buf].disable_autoformat = true
    write()
    vim.b[buf].disable_autoformat = nil
    vim.bo[buf].readonly = true
    write()
    vim.bo[buf].readonly = false
    vim.api.nvim_buf_set_name(buf, "fixture://virtual/file")
    write()
    vim.api.nvim_buf_set_name(buf, vim.fn.tempname())
    vim.bo[buf].binary = true
    write()
    vim.bo[buf].binary = false
    vim.bo[buf].filetype = "diff"
    write()
    vim.bo[buf].filetype = ""
    vim.b[buf].big_file = true
    write()
    vim.b[buf].big_file = nil
    vim.bo[buf].buftype = "nofile"
    write()
    vim.bo[buf].buftype = ""
    assert.same({}, calls)
    write()
    assert.equals(buf, calls[1].bufnr)
  end)

  it("leaves both kinds of custom Conform save handler in sole control", function()
    settings.configure({ editing = { format_on_save = true } })
    opts.format_on_save = { timeout_ms = 900 }
    write()
    opts.format_on_save, opts.format_after_save = nil, function()
      return {}
    end
    write()
    assert.same({}, calls)
  end)

  it("lets a real write finish when the formatter raises", function()
    settings.configure({ editing = { format_on_save = true } })
    package.loaded.conform.format = function()
      error("fixture error")
    end
    local path = vim.fn.tempname()
    vim.api.nvim_buf_set_name(buf, path)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "keep this" })
    vim.cmd("silent write")
    local content = vim.fn.readfile(path)
    vim.fn.delete(path)
    assert.same({ "keep this" }, content)
    assert.is_truthy(table.concat(notices):find("fixture error", 1, true))
  end)
end)
