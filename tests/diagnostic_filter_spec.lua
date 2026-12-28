describe("Trouble diagnostic filters", function()
  local api = vim.api
  local select, choose, source, other, ns
  local function filter()
    choose = nil
    api.nvim_feedkeys(" xf", "mx", false)
    return assert(choose)
  end
  before_each(function()
    select = vim.ui.select
    vim.ui.select = function(items, _, cb)
      choose = function(i)
        cb(items[i])
      end
    end
    source = api.nvim_get_current_buf()
    other = api.nvim_create_buf(true, false)
    ns = api.nvim_create_namespace("filter-test")
    for _, buf in ipairs({ source, other }) do
      local rows = {}
      for i = 1, 4 do
        rows[i] = { lnum = 0, col = 0, message = "item " .. i, severity = i }
      end
      vim.diagnostic.set(ns, buf, rows)
    end
  end)
  after_each(function()
    vim.ui.select = select
    require("trouble").close("diagnostics")
    vim.diagnostic.reset(ns)
    api.nvim_buf_delete(other, { force = true })
  end)
  it("changes and resets presentation without changing the published diagnostics", function()
    for i, count in ipairs({ 8, 2, 2, 4, 4, 1, 1, 2, 8 }) do
      filter()(i)
      local trouble = require("trouble")
      assert(
        vim.wait(2500, function()
          return vim.bo.filetype == "trouble"
            and #trouble.get_items({ mode = "diagnostics" }) == count
        end),
        "choice " .. i
      )
      for _, item in ipairs(trouble.get_items({ mode = "diagnostics" })) do
        if i >= 5 and i <= 8 then assert.equals(source, item.buf) end
        if i == 2 or i == 6 then assert.equals(1, item.severity) end
        if i == 3 or i == 7 then assert.equals(2, item.severity) end
        if i == 4 or i == 8 then assert.is_true(item.severity <= 2) end
      end
      assert.equals(8, #vim.diagnostic.get(nil, { namespace = ns }))
    end
  end)
  it("ignores replies for a repurposed window and repeated replies after cancel", function()
    local late = filter()
    api.nvim_set_current_buf(other)
    late(6)
    assert.is_false(require("trouble").is_open("diagnostics"))
    api.nvim_set_current_buf(source)
    local canceled = filter()
    canceled(nil)
    canceled(1)
    assert.is_false(require("trouble").is_open("diagnostics"))
  end)

  it("ignores cancellation and superseded choices", function()
    local stale = filter()
    filter()(nil)
    stale(1)
    assert.is_false(require("trouble").is_open("diagnostics"))
  end)
  it(
    "resolves a float against the underlying editor and ignores a choice after tab switches",
    function()
      local trouble = require("trouble")
      local float = api.nvim_open_win(
        api.nvim_create_buf(false, true),
        true,
        { relative = "editor", row = 1, col = 1, width = 10, height = 1 }
      )
      vim.bo.bufhidden = "wipe"
      filter()(6)
      assert(vim.wait(2000, function()
        return #trouble.get_items({ mode = "diagnostics" }) == 1
      end))
      assert.equals(source, trouble.get_items({ mode = "diagnostics" })[1].buf)
      if api.nvim_win_is_valid(float) then api.nvim_win_close(float, true) end
      local late = filter()
      vim.cmd.tabnew()
      late(3)
      assert.is_false(trouble.is_open("diagnostics"))
      vim.cmd.tabclose()
      assert.is_true(trouble.is_open("diagnostics"))
    end
  )
end)
