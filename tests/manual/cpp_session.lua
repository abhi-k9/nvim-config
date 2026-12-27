-- Invoked one operation at a time by portable-smoke.py. Return to the UI
-- between visits so input, scheduled callbacks and redraws can make progress.
local api, uv = vim.api, vim.uv
local probe, anchor, held, original_lines = {}, nil, {}, nil
local bare, parser, resources = ...
local root = vim.fn.getcwd()
assert(vim.v.vim_did_enter == 1 and #api.nvim_list_uis() == 1)
local inventory = dofile(resources)
local function draw()
  vim.cmd("redraw!")
end
local function measure(row, name, fn)
  local start = uv.hrtime()
  fn()
  row[name] = (uv.hrtime() - start) / 1e6
end
local function wait(fn, label)
  assert(vim.wait(15000, fn, 10), "timeout: " .. label)
end
local function client()
  return vim.lsp.get_clients({ name = "clangd", bufnr = 0 })[1]
end
local function ready()
  wait(function()
    local c = client()
    return c and c.initialized
  end, "clangd attachment")
  assert(#vim.lsp.get_clients({ name = "clangd" }) == 1, "duplicate clangd clients")
end

local progress, cancellations, safe = 0, 0, 0
api.nvim_create_autocmd("LspProgress", {
  callback = function(event)
    if event.data.params.token == "backgroundIndexProgress" then progress = progress + 1 end
  end,
})
api.nvim_create_autocmd("LspRequest", {
  callback = function(event)
    if event.data.request.type == "cancel" then cancellations = cancellations + 1 end
  end,
})
api.nvim_create_autocmd("SafeState", {
  callback = function()
    safe = safe + 1
  end,
})

if bare then
  vim.cmd("filetype plugin indent on")
  vim.o.hidden = true
  vim.lsp.config("clangd", {
    cmd = {
      vim.env.PORTABLE_CLANGD,
      "--compile-commands-dir=" .. root,
      "--background-index",
      "--clang-tidy",
      "--completion-style=detailed",
      "--header-insertion=iwyu",
    },
    root_dir = root,
    filetypes = { "cpp" },
  })
  if parser then
    api.nvim_create_autocmd("FileType", {
      pattern = "cpp",
      callback = function()
        vim.treesitter.start()
      end,
    })
  end
else
  require("lazy").load({ plugins = { "nvim-lspconfig" } })
end
vim.lsp.enable("clangd")

local function open(index, row)
  local name = ("src/g%02d/unit%05d.cpp"):format(index % 32, index)
  measure(row, "open", function()
    vim.cmd.edit(name)
    draw()
    assert(api.nvim_buf_get_lines(0, 2, 3, false)[1] == "int unit" .. index .. "(int x) {")
  end)
  local buf = api.nvim_get_current_buf()
  if parser then
    measure(row, "treesitter", function()
      wait(function()
        return vim.treesitter.highlighter.active[buf] ~= nil
      end, "C++ highlighter")
    end)
  end
  measure(row, "attach", ready)
  return buf
end

local function query(method, col)
  local res, err = client():request_sync("textDocument/" .. method, {
    textDocument = vim.lsp.util.make_text_document_params(),
    position = { line = 4, character = col },
  }, 10000, 0)
  assert(res, tostring(err) .. ": " .. method)
  assert(not res.err, method .. " request failed")
  return res.result
end
local function hover(row)
  measure(row, "hover", function()
    local result = query("hover", 12)
    assert(result and vim.inspect(result.contents):find("%f[%w]combine%f[%W]"), "wrong hover")
  end)
end
local function navigate(row, opened)
  hover(row)
  measure(row, "definition", function()
    local result = query("definition", 12)
    local first = assert(result and result[1], "missing definition")
    local path = vim.uri_to_fname(first.uri or first.targetUri)
    assert(
      uv.fs_realpath(path) == uv.fs_realpath(root .. "/include/common.hpp")
        and (first.range or first.targetSelectionRange).start.line == 2,
      "wrong definition target"
    )
  end)
  if opened then row.database_confirmed = (uv.hrtime() - opened) / 1e6 end
  measure(row, "completion", function()
    local result = query("completion", 13)
    for _, item in ipairs(result.items or result) do
      if item.filterText == "combine" or item.label:match("^%s*combine%f[%W]") then return end
    end
    error("missing combine completion")
  end)
end

-- An active highlighter only proves the parser loaded. A missing query
-- silently falls back to a different indenter on the measured newlines.
local function check_indent()
  if bare or not parser then return end
  assert(vim.treesitter.query.get("cpp", "indents"), "missing C++ indentation query")
  assert(vim.bo.indentexpr ~= "", "C++ indentation policy was not installed")
end

function probe.start()
  local row = {}
  local opened = uv.hrtime()
  anchor = open(0, row)
  check_indent()
  navigate(row, opened)
  return row
end
local function close(buf)
  if bare then
    api.nvim_set_current_buf(anchor)
    api.nvim_buf_delete(buf, {})
  else
    assert(require("config.util").delete_buffer_keep_windows(buf) == "deleted")
  end
  assert(not api.nvim_buf_is_valid(buf), "buffer survived deletion")
  api.nvim_set_current_buf(anchor)
  draw()
end
function probe.visit(index, check_hover, sample)
  local row = {}
  local buf = open(index, row)
  if check_hover and not sample then hover(row) end
  if sample then
    navigate(row)
    measure(row, "split", function()
      vim.cmd.vsplit()
      draw()
      vim.cmd.close()
    end)
    measure(row, "tab", function()
      vim.cmd("tab split")
      draw()
      vim.cmd.tabclose()
    end)
    assert(api.nvim_get_current_buf() == buf)
  end
  measure(row, "edit_redraw_undo", function()
    local line = api.nvim_buf_get_lines(buf, 3, 4, false)[1]
    api.nvim_buf_set_lines(buf, 3, 4, false, { line .. " // edited" })
    draw()
    vim.cmd("silent undo")
    assert(not vim.bo.modified and api.nvim_buf_get_lines(buf, 3, 4, false)[1] == line)
  end)
  measure(row, "close", function()
    close(buf)
  end)
  return row
end

function probe.keys(verify)
  if not verify then
    assert(api.nvim_get_current_buf() == anchor and not vim.bo.modified)
    original_lines = api.nvim_buf_line_count(anchor)
    api.nvim_win_set_cursor(0, { 4, 0 })
    return
  end
  if vim.fn.mode() ~= "n" or api.nvim_buf_line_count(anchor) ~= original_lines + 1 then
    return false
  end
  assert(api.nvim_buf_get_lines(anchor, 4, 5, false)[1]:find("// typed", 1, true))
  draw()
  vim.cmd("silent undo")
  assert(not vim.bo.modified and api.nvim_buf_line_count(anchor) == original_lines)
  return true
end

function probe.diagnostics()
  local row = {}
  local function errors()
    return vim.diagnostic.get(anchor, { severity = vim.diagnostic.severity.ERROR })
  end
  measure(row, "diagnostic", function()
    api.nvim_buf_set_lines(anchor, 3, 4, false, { "  int value = portable_undefined;" })
    wait(function()
      for _, d in ipairs(errors()) do
        if d.message:find("portable_undefined", 1, true) then return true end
      end
    end, "missing diagnostic")
  end)
  measure(row, "clear", function()
    vim.cmd("silent undo")
    wait(function()
      return #errors() == 0
    end, "stale diagnostic")
  end)
  return row
end

function probe.large()
  local row = {}
  measure(row, "large_open", function()
    vim.cmd.edit("generated.cpp")
    draw()
  end)
  local buf = api.nvim_get_current_buf()
  vim.wait(200)
  assert(vim.b.big_file and not vim.treesitter.highlighter.active[buf], "large-file protection")
  assert(#vim.lsp.get_clients({ bufnr = buf }) == 0, "LSP attached to large file")
  close(buf)
  return row
end

local timer, lag
function probe.clock(start)
  if not start then
    timer:stop()
    timer:close()
    return lag
  end
  local last = uv.hrtime()
  lag, timer = {}, assert(uv.new_timer())
  timer:start(20, 20, function()
    local now = uv.hrtime()
    lag[#lag + 1] = math.max(0, (now - last) / 1e6 - 20)
    last = now
  end)
end

function probe.hold(index)
  held[#held + 1] = open(index, {})
end
function probe.switch(index)
  local row = {}
  measure(row, "switch", function()
    api.nvim_set_current_buf(held[index])
    draw()
    assert(api.nvim_get_current_buf() == held[index])
  end)
  return row
end
function probe.release()
  api.nvim_set_current_buf(anchor)
  local row = {}
  measure(row, "bulk_close", function()
    if bare then
      for _, buf in ipairs(held) do
        api.nvim_buf_delete(buf, {})
      end
    else
      assert(require("config.util").delete_buffers_keep_windows(held).deleted == #held)
    end
    draw()
  end)
  for _, buf in ipairs(held) do
    assert(not api.nvim_buf_is_valid(buf), "held buffer survived bulk closure")
  end
  held = {}
  return row
end

function probe.session()
  local auto, row = require("auto-session"), {}
  vim.cmd.vsplit("src/g01/unit00001.cpp")
  ready()
  measure(row, "session_save", function()
    assert(auto.save_session(root))
  end)
  vim.cmd("only | enew")
  measure(row, "session_restore", function()
    assert(auto.restore_session(root))
    wait(function()
      local files = {}
      for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
        local buf = api.nvim_win_get_buf(win)
        files[vim.fs.basename(api.nvim_buf_get_name(buf))] = buf
      end
      anchor = files["unit00000.cpp"]
      return anchor and files["unit00001.cpp"] and #api.nvim_tabpage_list_wins(0) == 2
    end, "missing restored splits")
    draw()
    ready()
  end)
  return row
end
function probe.reset()
  vim.cmd.only()
  api.nvim_set_current_buf(anchor)
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if buf ~= anchor and vim.bo[buf].filetype == "cpp" then close(buf) end
  end
  ready()
  check_indent()
  -- Leave a protected file loaded alongside the restored source. Scoper
  -- must verify the replacement without waiting for a forbidden attachment.
  vim.cmd.edit("generated.cpp")
  local protected = api.nvim_get_current_buf()
  api.nvim_set_current_buf(anchor)
  assert(api.nvim_buf_is_loaded(protected) and vim.b[protected].big_file)
  return protected
end
function probe.restart(protected)
  local old = client().id
  vim.cmd.ScoperLspReload()
  wait(function()
    local current = client()
    return current and current.id ~= old and current.initialized and #vim.lsp.get_clients() == 1
  end, "clangd replacement")
  wait(function()
    local state = require("scoper").status_snapshot().lsp.restart
    return state and state.state == "attached" and vim.tbl_contains(state.attached, client().id)
  end, "Scoper replacement confirmation")
  assert(api.nvim_buf_is_loaded(protected) and #vim.lsp.get_clients({ bufnr = protected }) == 0)
  navigate({})
end
function probe.stop()
  client():stop()
end
function probe.detached()
  wait(function()
    return #vim.lsp.get_clients() == 0
  end, "client removal")
end

function probe.snapshot(boundary)
  if boundary == "safe" then api.nvim_exec_autocmds("SafeState", {}) end
  local snap = inventory.snapshot(boundary == "gc")
  snap.progress, snap.cancellations, snap.safe = progress, cancellations, safe
  return snap
end
return probe
