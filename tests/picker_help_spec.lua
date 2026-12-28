describe("live picker help", function()
  local prompt, picker, buffers, current, columns, lines, messages, notify, tabs

  local confirm, questions, answers, files

  local function make_file(suffix, contents)
    local path = vim.fn.tempname() .. " [picker]-help-" .. suffix .. ".txt"
    files[#files + 1] = path
    local file = assert(io.open(path, "wb"))
    assert(file:write(contents or "original\n"))
    assert(file:close())
    local buf = vim.fn.bufadd(path)
    vim.fn.bufload(buf)
    vim.bo[buf].buflisted = true
    buffers[#buffers + 1] = buf
    return buf
  end

  local function filter_to(buf)
    -- Fuzzy matching includes Plenary's randomized temp directories. Keep
    -- the bracketed marker and suffix in one search term to isolate this row.
    picker:set_prompt(vim.fs.basename(vim.api.nvim_buf_get_name(buf)))
    assert.is_true(vim.wait(2000, function()
      local row = picker:get_selection()
      return picker.manager:num_results() == 1 and row and row.bufnr == buf
    end, 10))
  end

  local function select_row(buf, mark)
    for index = 1, picker.manager:num_results() do
      if picker.manager:get_entry(index).bufnr == buf then
        local row = picker:get_row(index)
        picker:set_selection(row)
        if mark then picker:add_selection(row) end
        return
      end
    end
    error("Missing buffer " .. buf)
  end

  local function edit(buf, text)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { text })
  end

  local function lines_of(buf)
    return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  end

  local function bytes(buf)
    local file = assert(io.open(vim.api.nvim_buf_get_name(buf), "rb"))
    local contents = file:read("*a")
    file:close()
    return contents
  end

  local function disk(buf)
    return vim.fn.readfile(vim.api.nvim_buf_get_name(buf))
  end

  local function mapping(mode, lhs)
    local function code(key)
      return vim.api.nvim_replace_termcodes(key, true, true, true)
    end
    for _, key in ipairs(vim.api.nvim_buf_get_keymap(prompt, mode)) do
      if code(key.lhs) == code(lhs) then return key end
    end
  end

  local function help_text()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if
        vim.api.nvim_buf_is_valid(buf)
        and vim.api.nvim_buf_get_name(buf):match("_TelescopeWhichKey$")
      then
        return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
      end
    end
  end

  local function open(shortcut)
    if shortcut then
      vim.cmd.normal(vim.g.mapleader .. shortcut)
    else
      require("telescope.builtin").buffers({ initial_mode = "normal", previewer = false })
    end
    assert.equals("TelescopePrompt", vim.bo.filetype)
    prompt = vim.api.nvim_get_current_buf()
    picker = require("telescope.actions.state").get_current_picker(prompt)
    local finished = false
    picker:register_completion_callback(function()
      finished = true
    end)
    assert.is_true(vim.wait(2000, function()
      return finished
    end, 10))
  end

  before_each(function()
    require("lazy.core.loader").load("telescope.nvim", { cmd = "picker help spec" })
    current, columns, lines = vim.api.nvim_get_current_win(), vim.o.columns, vim.o.lines
    tabs = {}
    for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
      tabs[tab] = true
    end
    vim.o.columns, vim.o.lines = 220, 60
    buffers, files = {}, {}
    for i = 1, 3 do
      make_file(i)
    end
    confirm, questions, answers = vim.fn.confirm, {}, {}
    vim.fn.confirm = function(text, choices, default)
      questions[#questions + 1] = { text = text, choices = choices, default = default }
      assert.is_true(#answers > 0, "Unexpected confirmation: " .. text)
      return table.remove(answers, 1)
    end
    notify, messages = vim.notify, {}
    vim.notify = function(message)
      messages[#messages + 1] = message
    end
  end)

  after_each(function()
    vim.fn.confirm = confirm
    if prompt and vim.api.nvim_buf_is_valid(prompt) then
      require("telescope.actions").close(prompt)
    end
    for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
      if not tabs[tab] then
        vim.api.nvim_set_current_tabpage(tab)
        vim.cmd("tabclose!")
      end
    end
    if vim.api.nvim_win_is_valid(current) then vim.api.nvim_set_current_win(current) end
    for _, buf in ipairs(buffers) do
      if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_delete(buf, { force = true }) end
    end
    for _, path in ipairs(files) do
      vim.fn.delete(path)
    end
    vim.o.columns, vim.o.lines, vim.notify = columns, lines, notify
    prompt, picker = nil, nil
  end)

  it("opens the listed-buffer picker if the scope extension is unavailable", function()
    local telescope = require("telescope")
    local load = telescope.load_extension
    telescope.load_extension = function()
      error("scope unavailable")
    end
    local listed = vim.tbl_filter(function(buf)
      return vim.bo[buf].buflisted
    end, vim.api.nvim_list_bufs())
    local ok, err = pcall(open, "fB")
    telescope.load_extension = load
    assert.is_true(ok, tostring(err))
    local rows = {}
    for entry in picker.manager:iter() do
      rows[#rows + 1] = entry.bufnr
    end
    table.sort(rows)
    table.sort(listed)
    assert.same(listed, rows)
    assert.is_truthy(table.concat(messages, "\n"):find("listed buffers", 1, true))
  end)

  it("shows real named buffer actions without changing literal query text or focus", function()
    open()
    picker:set_prompt("literal_?g?")
    local before = vim.api.nvim_buf_get_lines(prompt, 0, -1, false)
    local win = vim.api.nvim_get_current_win()
    assert.is_not_nil(mapping("i", "<F1>"))
    assert.is_nil(mapping("i", "g?"))
    assert.is_nil(mapping("i", "?"))
    mapping("n", "<F1>").callback()
    local text = help_text()
    assert.is_truthy(text, vim.inspect(messages))
    assert.is_truthy(text:find("Close buffers (keep windows)", 1, true), text)
    for _, desc in ipairs({
      "Save buffers",
      "Save and close",
      "Discard edits",
      "Mark all matches",
      "Unmark matches",
    }) do
      assert.is_truthy(text:find(desc, 1, true), text)
    end
    assert.is_truthy(text:find("Mark buffer and next", 1, true), text)
    assert.is_truthy(text:find("Show picker shortcuts", 1, true), text)
    assert.is_truthy(mapping("i", "<C-y>").desc:find("Copy full path", 1, true))
    assert.same(before, vim.api.nvim_buf_get_lines(prompt, 0, -1, false))
    assert.equals(win, vim.api.nvim_get_current_win())
    assert.is_not_nil(mapping("n", "g?"))
  end)

  it("marks just the filtered results and saves those rows in place", function()
    local a, b, c = unpack(buffers)
    for _, buf in ipairs(buffers) do
      edit(buf, "draft " .. buf)
    end
    open("fb")
    filter_to(b)
    mapping("i", "<M-a>").callback()
    assert.equals(1, #picker:get_multi_selection())
    mapping("n", "<M-u>").callback()
    assert.equals(0, #picker:get_multi_selection())
    mapping("i", "<M-a>").callback()
    answers = { 1 }
    mapping("i", "<M-s>").callback()
    assert.same({ "draft " .. b }, disk(b))
    assert.is_false(vim.bo[b].modified)
    assert.is_true(vim.wait(2000, function()
      local row = picker:get_selection()
      return row and row.bufnr == b and not row.indicator:find("+", 1, true)
    end, 10))
    assert.equals(prompt, vim.api.nvim_get_current_buf())
    assert.is_truthy(vim.api.nvim_get_current_line():find("help-2", 1, true))
    for _, buf in ipairs({ a, c }) do
      assert.is_true(vim.bo[buf].modified)
      assert.same({ "original" }, disk(buf))
    end
  end)

  it("honors hidden marks after a reorder without acting on the unmarked highlight", function()
    local a, b, c = unpack(buffers)
    local line = require("bufferline")
    vim.api.nvim_set_current_buf(c)
    line.move_to(1)
    assert.equals(c, line.get_elements({ refresh = true }).elements[1].id)
    for _, buf in ipairs(buffers) do
      edit(buf, "draft")
    end
    open("fB")
    select_row(a, true)
    select_row(b, true)
    filter_to(c)
    answers = { 3 }
    mapping("i", "<M-s>").callback()
    assert.equals(1, #questions)
    assert.is_truthy(questions[1].text:find("hidden marks", 1, true))
    assert.same({ "draft" }, disk(a))
    assert.same({ "draft" }, disk(b))
    assert.same({ "original" }, disk(c))
    assert.is_true(vim.bo[c].modified)
  end)

  it("asks in mark order and cancels before discarding any edits", function()
    local a, b, c = unpack(buffers)
    for _, buf in ipairs(buffers) do
      edit(buf, "unsaved")
    end
    open("fb")
    select_row(c, true)
    select_row(a, true)
    select_row(b, true)
    answers = { 1, 0 }
    mapping("n", "<M-r>").callback()
    assert.equals(2, #questions)
    assert.is_truthy(questions[1].text:find("help-3", 1, true))
    assert.is_truthy(questions[2].text:find("help-1", 1, true))
    assert.is_truthy(questions[1].choices:find("&All", 1, true))
    assert.equals(4, questions[1].default)
    assert.equals(3, #picker:get_multi_selection())
    for _, buf in ipairs(buffers) do
      assert.same({ "unsaved" }, lines_of(buf))
    end

    answers = { 2, 3 }
    mapping("i", "<M-r>").callback()
    assert.equals(4, #questions)
    assert.same({ "unsaved" }, lines_of(c))
    assert.is_true(vim.bo[c].modified)
    for _, buf in ipairs({ a, b }) do
      assert.same({ "original" }, lines_of(buf))
      assert.is_false(vim.bo[buf].modified)
    end
    for _, buf in ipairs(buffers) do
      assert.same({ "original" }, disk(buf))
    end
  end)

  it("does not discard a newer edit or a file that vanished after approval", function()
    local a, b, c = unpack(buffers)
    for _, buf in ipairs(buffers) do
      edit(buf, "draft")
    end
    open("fb")
    for _, buf in ipairs(buffers) do
      select_row(buf, true)
    end
    vim.api.nvim_create_autocmd("BufReadPost", {
      buf = a,
      once = true,
      callback = function()
        edit(b, "newer")
        vim.fn.delete(vim.api.nvim_buf_get_name(c))
      end,
    })
    answers = { 3 }
    mapping("i", "<M-r>").callback()
    assert.same({ "original" }, lines_of(a))
    assert.same({ "newer" }, lines_of(b))
    assert.same({ "draft" }, lines_of(c))
    assert.is_true(vim.bo[b].modified)
    assert.is_true(vim.bo[c].modified)
  end)

  it("protects edits from a successful post-read hook on the next close", function()
    local buf = buffers[1]
    edit(buf, "approved draft")
    open("fb")
    select_row(buf)
    vim.api.nvim_create_autocmd("BufReadPost", {
      buf = buf,
      once = true,
      callback = function()
        edit(buf, "newer draft")
      end,
    })
    answers = { 1 }
    mapping("n", "<M-r>").callback()
    assert.same({ "newer draft" }, lines_of(buf))
    assert.is_true(vim.bo[buf].modified)
    mapping("n", "<C-d>").callback()
    assert.equals(1, #questions)
    assert.same({ "newer draft" }, lines_of(buf))
    assert.equals("original\n", bytes(buf))
  end)

  it("skips a marked file if its output options change after approval", function()
    local a, b = unpack(buffers)
    edit(a, "first")
    edit(b, "second")
    open("fB")
    select_row(a, true)
    select_row(b, true)
    vim.api.nvim_create_autocmd("BufReadPost", {
      buf = a,
      once = true,
      callback = function()
        vim.bo[b].fileformat = "dos"
      end,
    })
    answers = { 3 }
    mapping("n", "<M-r>").callback()
    assert.same({ "original" }, lines_of(a))
    assert.same({ "second" }, lines_of(b))
    assert.equals("dos", vim.bo[b].fileformat)
    vim.fn.confirm = function()
      vim.bo[b].bomb = true
      return 3
    end
    mapping("n", "<M-x>").callback()
    assert.is_false(vim.api.nvim_buf_is_valid(a))
    assert.is_true(vim.bo[b].modified)
    assert.equals("original\n", bytes(b))
    assert.matches("changed since confirmation", table.concat(messages))
  end)

  it("keeps the original edits when a reload hook aborts the read", function()
    local buf = buffers[1]
    edit(buf, "irreplaceable")
    open("fb")
    select_row(buf)
    vim.api.nvim_create_autocmd("BufReadPre", {
      buf = buf,
      once = true,
      callback = function()
        error("cannot reload")
      end,
    })
    answers = { 1 }
    mapping("n", "<M-r>").callback()
    assert.same({ "original" }, disk(buf))
    assert.same({ "irreplaceable" }, lines_of(buf))
    assert.is_true(vim.bo[buf].modified)
    assert.equals(prompt, vim.api.nvim_get_current_buf())
  end)

  local bom = "\239\187\191"
  local function abort_read(buf, event, callback)
    vim.api.nvim_create_autocmd(event, {
      buf = buf,
      once = true,
      callback = function()
        if callback then callback() end
        error("read interrupted")
      end,
    })
  end

  -- Description, original bytes, expected bytes and optional replacement lines.
  for _, case in ipairs({
    { "UTF-8 BOM and CRLF without a final newline", bom .. "one\r\nkeep", bom .. "draft\r\nkeep" },
    { "DOS end-of-file marker", "one\r\nkeep\r\n\026", "draft\r\nkeep\r\n\026" },
    { "Latin-1", "caf\233\nkeep", "d\233j\224\nkeep", { "déjà" } },
    { "UTF-16LE", "\255\254a\0\n\0", "\255\254b\0\n\0", { "b" } },
    { "LF", "one\nkeep\n", "draft\nkeep\n" },
    { "deleted last line", "one\n", "", {} },
    { "one blank line", "", "\n", { "" } },
  }) do
    it("recovers exact write bytes after BufReadPre fails with " .. case[1], function()
      local buf = make_file("bytes", case[2])
      vim.bo[buf].fixendofline = false
      vim.api.nvim_buf_set_lines(buf, 0, 1, false, case[4] or { "draft" })
      local draft = lines_of(buf)
      open("fb")
      select_row(buf)
      abort_read(buf, "BufReadPre")
      answers = { 1 }
      mapping("n", "<M-r>").callback()
      assert.equals(case[2], bytes(buf))
      assert.same(draft, lines_of(buf))
      assert.is_true(vim.bo[buf].modified)
      assert.is_true(vim.bo[buf].readonly)
      -- Deliberately override the read failure's protection only on this fixture.
      vim.api.nvim_buf_call(buf, function()
        vim.cmd("silent write!")
      end)
      assert.equals(case[3], bytes(buf))
    end)
  end

  it("recovers the draft's chosen output format and keeps read-hook protections", function()
    local buf = buffers[1]
    local bo = vim.bo[buf]
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "été", "keep" })
    bo.fileencoding, bo.fileformat = "latin1", "dos"
    bo.fixendofline, bo.endofline = false, false
    open("fb")
    select_row(buf)
    abort_read(buf, "BufReadPost", function()
      bo.binary, bo.fixendofline = true, true
      bo.readonly, bo.modifiable = true, false
    end)
    answers = { 1 }
    mapping("i", "<M-r>").callback()
    assert.equals("original\n", bytes(buf))
    assert.same({ "été", "keep" }, lines_of(buf))
    assert.is_true(bo.modified)
    assert.is_true(bo.readonly)
    assert.is_false(bo.modifiable)
    assert.is_false(bo.binary)
    assert.is_false(bo.fixendofline)
    assert.equals("latin1", bo.fileencoding)
    vim.api.nvim_buf_call(buf, function()
      vim.cmd("silent write!")
    end)
    assert.equals("\233t\233\r\nkeep", bytes(buf))
  end)

  it("keeps newer edits and their options if read callbacks fail in a mixed batch", function()
    local a, b, c = unpack(buffers)
    for _, buf in ipairs(buffers) do
      edit(buf, "draft")
      vim.bo[buf].fileformat = "dos"
      vim.bo[buf].bomb = true
    end
    open("fb")
    local ready = false
    picker:register_completion_callback(function()
      ready = true
    end)
    picker:set_prompt("help-")
    assert.is_true(vim.wait(2000, function()
      return ready and picker.manager:num_results() == 3 and picker:get_selection() ~= nil
    end, 10))
    for _, buf in ipairs({ c, a, b }) do
      select_row(buf, true)
    end
    local selected = picker.manager:get_entry(2).bufnr
    select_row(selected)
    local query = vim.api.nvim_get_current_line()
    for _, buf in ipairs({ a, b }) do
      abort_read(buf, buf == a and "BufReadPre" or "BufReadPost", function()
        edit(buf, "newer " .. buf)
        vim.bo[buf].fileformat = "unix"
        vim.bo[buf].endofline = false
        vim.bo[buf].fixendofline = false
      end)
    end
    answers = { 3 }
    mapping("i", "<M-r>").callback()
    for _, buf in ipairs(buffers) do
      assert.equals("original\n", bytes(buf))
    end
    for _, buf in ipairs({ a, b }) do
      assert.same({ "newer " .. buf }, lines_of(buf))
      assert.is_true(vim.bo[buf].modified)
      assert.equals("unix", vim.bo[buf].fileformat)
      assert.is_false(vim.bo[buf].endofline)
    end
    assert.same({ "original" }, lines_of(c))
    assert.is_false(vim.bo[c].modified)
    assert.equals("unix", vim.bo[c].fileformat)
    assert.is_false(vim.bo[c].bomb)
    assert.equals(prompt, vim.api.nvim_get_current_buf())
    -- Wait for the displayed protection and saved-state flags. Checking
    -- immediately can miss a deferred refresh moving selection to row one.
    assert.is_true(vim.wait(2000, function()
      local rows = vim.api.nvim_buf_get_lines(picker.results_bufnr, 0, -1, false)
      local text = table.concat(rows, "\n")
      return text:find("h=+", 1, true) and text:find("h   ", 1, true) ~= nil
    end, 10))
    assert.equals(query, vim.api.nvim_get_current_line())
    assert.equals(selected, picker:get_selection().bufnr)
    assert.same(
      { c, a, b },
      vim.tbl_map(function(entry)
        return entry.bufnr
      end, picker:get_multi_selection())
    )
  end)

  it("keeps a hidden large draft in its own Scope tab when a post-read hook fails", function()
    local tab = vim.api.nvim_get_current_tabpage()
    vim.cmd.tabnew()
    local owner = vim.api.nvim_get_current_tabpage()
    local body = ("0123456789abcdef"):rep(8) .. "\r\n"
    local original = body:rep(8192) .. "original"
    local buf = make_file("large", original)
    vim.api.nvim_win_set_buf(0, buf)
    vim.bo[buf].fixendofline = false
    vim.api.nvim_buf_set_lines(buf, -2, -1, false, { "draft" })
    vim.api.nvim_win_set_buf(0, make_file("visible"))
    vim.api.nvim_set_current_tabpage(tab)
    open("fB")
    select_row(buf, true)
    local scope = require("scope")
    assert.is_true(vim.tbl_contains(scope.buffers(owner), buf))
    assert.same({}, vim.fn.win_findbuf(buf))
    abort_read(buf, "BufReadPost", function()
      vim.bo[buf].fileformat = "unix"
      vim.bo[buf].endofline = true
    end)
    answers = { 1 }
    mapping("i", "<M-r>").callback()
    assert.equals(tab, vim.api.nvim_get_current_tabpage())
    assert.equals(prompt, vim.api.nvim_get_current_buf())
    assert.is_true(vim.tbl_contains(scope.buffers(owner), buf))
    assert.is_false(vim.tbl_contains(scope.buffers(tab), buf))
    assert.is_false(vim.bo[buf].buflisted)
    assert.same({}, vim.fn.win_findbuf(buf))
    assert.is_true(vim.bo[buf].modified)
    assert.equals(original, bytes(buf))
    vim.api.nvim_buf_call(buf, function()
      vim.cmd("silent write!")
    end)
    assert.equals(body:rep(8192) .. "draft", bytes(buf))
  end)

  it("skips files deleted or replaced during reload confirmation", function()
    local a, b, c = unpack(buffers)
    for _, buf in ipairs(buffers) do
      edit(buf, "draft")
    end
    open("fb")
    for _, buf in ipairs(buffers) do
      select_row(buf, true)
    end
    vim.fn.confirm = function()
      assert.equals(0, vim.fn.delete(files[1]))
      local replacement = vim.fn.tempname()
      vim.fn.writefile({ "replacement" }, replacement)
      assert(vim.uv.fs_rename(replacement, files[2]))
      return 3
    end
    mapping("n", "<M-r>").callback()
    assert.equals(0, vim.fn.filereadable(files[1]))
    assert.equals("replacement\n", bytes(b))
    assert.equals("original\n", bytes(c))
    assert.matches("file changed since confirmation", table.concat(messages))
    for _, buf in ipairs({ a, b }) do
      assert.same({ "draft" }, lines_of(buf))
      assert.is_true(vim.bo[buf].modified)
    end
    assert.same({ "original" }, lines_of(c))
    assert.is_false(vim.bo[c].modified)
  end)

  it("skips a deleted save target but still creates a confirmed new file", function()
    local a, b = unpack(buffers)
    local new = vim.fn.tempname() .. "-new.txt"
    files[#files + 1] = new
    vim.api.nvim_buf_set_name(b, new)
    edit(a, "keep draft")
    edit(b, "new file")
    open("fb")
    select_row(a, true)
    select_row(b, true)
    vim.fn.confirm = function()
      assert.equals(0, vim.fn.delete(files[1]))
      return 3
    end
    mapping("i", "<M-x>").callback()
    assert.is_nil(vim.uv.fs_stat(files[1]))
    assert.is_true(vim.bo[a].modified)
    assert.same({ "keep draft" }, lines_of(a))
    assert.same({ "new file" }, vim.fn.readfile(new))
    assert.is_false(vim.api.nvim_buf_is_valid(b))
  end)

  it("never writes or reloads unnamed drafts or read-only files", function()
    local draft = vim.api.nvim_create_buf(true, false)
    buffers[#buffers + 1] = draft
    local file = buffers[1]
    edit(draft, "draft")
    edit(file, "protected")
    vim.bo[file].readonly = true
    open("fb")
    select_row(draft, true)
    select_row(file, true)
    for _, key in ipairs({ "<M-s>", "<M-r>", "<M-x>", "<C-d>" }) do
      mapping("i", key).callback()
    end
    assert.equals(0, #questions)
    assert.same({ "draft" }, lines_of(draft))
    assert.same({ "protected" }, lines_of(file))
    assert.same({ "original" }, disk(file))
    assert.is_true(vim.bo[draft].modified)
    assert.is_true(vim.bo[file].modified)
  end)

  it("saves before closing and keeps failed writes and post-save edits open", function()
    local a, b, c = unpack(buffers)
    local path = vim.api.nvim_buf_get_name(a)
    for _, buf in ipairs(buffers) do
      edit(buf, "write me")
    end
    open("fb")
    for _, buf in ipairs(buffers) do
      select_row(buf, true)
    end
    vim.api.nvim_create_autocmd("BufWritePre", {
      buf = b,
      once = true,
      callback = function()
        error("refused write")
      end,
    })
    vim.api.nvim_create_autocmd("BufWritePost", {
      buf = c,
      once = true,
      callback = function()
        edit(c, "after write")
      end,
    })
    answers = { 3 }
    mapping("n", "<M-x>").callback()
    assert.equals(1, #questions)
    assert.is_false(vim.api.nvim_buf_is_valid(a))
    assert.same({ "write me" }, vim.fn.readfile(path))
    assert.same({ "original" }, disk(b))
    assert.same({ "write me" }, lines_of(b))
    assert.same({ "write me" }, disk(c))
    assert.same({ "after write" }, lines_of(c))
    assert.is_true(vim.bo[b].modified)
    assert.is_true(vim.bo[c].modified)
    assert.equals(prompt, vim.api.nvim_get_current_buf())
  end)

  it("keeps edits dirty if a post-write hook throws before the picker can observe them", function()
    local buf = buffers[1]
    edit(buf, "saved")
    open("fb")
    select_row(buf)
    vim.api.nvim_create_autocmd("BufWritePost", {
      buf = buf,
      once = true,
      callback = function()
        edit(buf, "newer unsaved work")
        error("post-write failure")
      end,
    })
    answers = { 1 }
    mapping("i", "<M-x>").callback()
    assert.same({ "saved" }, disk(buf))
    assert.same({ "newer unsaved work" }, lines_of(buf))
    assert.is_true(vim.bo[buf].modified)
    -- A normal close must still skip the new edit without asking.
    mapping("i", "<C-d>").callback()
    assert.same({ "newer unsaved work" }, lines_of(buf))
    assert.equals(1, #questions)
  end)

  it("keeps a saved buffer renamed by a later write in the batch", function()
    local a, b = unpack(buffers)
    local renamed = vim.fn.tempname() .. "-renamed.txt"
    files[#files + 1] = renamed
    edit(a, "first")
    edit(b, "second")
    open("fB")
    select_row(a, true)
    select_row(b, true)
    vim.api.nvim_create_autocmd("BufWritePost", {
      buf = b,
      once = true,
      callback = function()
        vim.api.nvim_buf_set_name(a, renamed)
      end,
    })
    answers = { 3 }
    mapping("n", "<M-x>").callback()
    assert.same({ "first" }, vim.fn.readfile(files[1]))
    assert.same({ "second" }, vim.fn.readfile(files[2]))
    assert.equals(0, vim.fn.filereadable(renamed))
    assert.is_false(vim.api.nvim_buf_is_valid(b))
    assert.is_true(vim.api.nvim_buf_is_valid(a))
    assert.same({ "first" }, lines_of(a))
    assert.matches("changed since confirmation", table.concat(messages))
    assert.equals(prompt, vim.api.nvim_get_current_buf())
  end)

  it("honors Cancel and then Yes for one highlighted buffer on either close key", function()
    local buf = buffers[1]
    open("fb")
    select_row(buf)
    answers = { 2, 1 }
    mapping("i", "<M-d>").callback()
    assert.is_true(vim.api.nvim_buf_is_valid(buf))
    assert.equals(2, questions[1].default)
    assert.is_nil(questions[1].choices:find("&All", 1, true))
    mapping("n", "<C-d>").callback()
    assert.is_false(vim.api.nvim_buf_is_valid(buf))
    assert.is_true(vim.api.nvim_buf_is_valid(buffers[2]))
  end)

  it("saves and reloads a different tab's file without adopting it", function()
    local tab = vim.api.nvim_get_current_tabpage()
    vim.cmd.tabnew()
    local owner = vim.api.nvim_get_current_tabpage()
    local buf = make_file("other")
    vim.api.nvim_win_set_buf(0, buf)
    edit(buf, "first")
    vim.api.nvim_set_current_tabpage(tab)
    open("fB")
    assert.is_false(vim.bo[buf].buflisted)
    select_row(buf)
    answers = { 1, 1 }
    mapping("n", "<M-s>").callback()
    assert.same({ "first" }, disk(buf))
    assert.is_false(vim.bo[buf].buflisted)
    edit(buf, "second")
    select_row(buf)
    mapping("i", "<M-r>").callback()
    assert.same({ "first" }, lines_of(buf))
    assert.is_false(vim.bo[buf].modified)
    assert.is_false(vim.bo[buf].buflisted)
    assert.equals(tab, vim.api.nvim_get_current_tabpage())
    assert.equals(prompt, vim.api.nvim_get_current_buf())
    select_row(buf)
    require("telescope.actions").select_default(prompt)
    assert.equals(owner, vim.api.nvim_get_current_tabpage())
    assert.equals(buf, vim.api.nvim_get_current_buf())
  end)

  it(
    "bulk-closes marked buffers while retaining unsaved rows, the picker and editor windows",
    function()
      open("fb")
      vim.bo[buffers[2]].modified = true
      local windows = {}
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if vim.api.nvim_win_get_config(win).relative == "" then windows[#windows + 1] = win end
      end
      select_row(buffers[1], true)
      select_row(buffers[2], true)
      assert.equals(2, #picker:get_multi_selection())
      assert.is_not_nil(mapping("n", "<C-d>"))
      answers = { 1 }
      mapping("i", "<C-d>").callback()
      assert.is_false(vim.api.nvim_buf_is_valid(buffers[1]) and vim.bo[buffers[1]].buflisted)
      assert.is_true(vim.api.nvim_buf_is_valid(buffers[2]))
      assert.is_true(vim.bo[buffers[2]].modified)
      assert.is_true(vim.api.nvim_buf_is_valid(prompt))
      for _, win in ipairs(windows) do
        assert.is_true(vim.api.nvim_win_is_valid(win))
      end
      assert.is_true(#messages > 0)
    end
  )

  it("does not refresh a picker closed by a buffer deletion hook", function()
    open()
    select_row(buffers[1])
    vim.api.nvim_create_autocmd("BufDelete", {
      buf = buffers[1],
      once = true,
      callback = function()
        require("telescope.actions").close(prompt)
      end,
    })
    local refreshed = false
    picker.delete_selection = function()
      refreshed = true
    end
    answers = { 1 }
    mapping("n", "<C-d>").callback()
    assert.is_false(vim.api.nvim_buf_is_valid(prompt))
    assert.is_false(refreshed)
  end)

  for _, shortcut in ipairs({ "fb", "fB" }) do
    it("keeps the prompt and both tabs' own files after a shared close via " .. shortcut, function()
      local first, second, shared = unpack(buffers)
      local left = vim.api.nvim_get_current_tabpage()
      vim.bo[second].buflisted = false
      vim.api.nvim_set_current_buf(first)
      vim.api.nvim_set_current_buf(shared)
      vim.cmd.tabnew()
      local other = vim.api.nvim_get_current_win()
      vim.bo[second].buflisted = true
      vim.api.nvim_set_current_buf(second)
      vim.api.nvim_set_current_buf(shared)
      vim.api.nvim_set_current_tabpage(left)
      open(shortcut)
      select_row(shared)
      answers = { 1 }
      mapping("i", "<C-d>").callback()
      assert.equals(prompt, vim.api.nvim_get_current_buf())
      assert.is_false(vim.api.nvim_buf_is_valid(shared))
      assert.equals(first, vim.api.nvim_win_get_buf(current))
      assert.equals(second, vim.api.nvim_win_get_buf(other))
      assert.is_false(vim.bo[second].buflisted)
      assert.is_true(vim.bo[first].buflisted)
    end)
  end

  it("shares a file via Ctrl-W only from a picker opened for the current session", function()
    local here = vim.api.nvim_get_current_tabpage()
    vim.api.nvim_set_current_buf(buffers[1])
    vim.cmd.tabnew()
    local owner = vim.api.nvim_get_current_tabpage()
    local remote = make_file("remote")
    vim.api.nvim_set_current_buf(remote)
    edit(remote, "still editing")
    vim.api.nvim_set_current_tabpage(here)
    open("fB")
    select_row(remote)
    -- Even with the same tabs and files, restoring their membership
    -- invalidates a pending action in the old picker.
    local session, previous = require("config.session"), vim.g.ScopeState
    session.save_scopes()
    local applied = session.restore_scopes()
    vim.g.ScopeState = previous
    assert.is_true(applied)
    mapping("i", "<C-w>").callback()
    assert.equals(buffers[1], vim.api.nvim_get_current_buf())
    assert.is_false(vim.bo[remote].buflisted)

    open("fB")
    select_row(remote)
    mapping("i", "<C-w>").callback()
    assert.equals(here, vim.api.nvim_get_current_tabpage())
    assert.equals(remote, vim.api.nvim_get_current_buf())
    assert.is_true(vim.bo[remote].buflisted)
    assert.is_true(vim.tbl_contains(require("scope").buffers(owner), remote))
    assert.same({ "still editing" }, lines_of(remote))
    assert.same({ "original" }, disk(remote))
  end)

  it("shares buffer actions and hints with the all-tabs extension", function()
    local original_tab = vim.api.nvim_get_current_tabpage()
    vim.cmd("tabnew")
    local other_tab = vim.api.nvim_get_current_tabpage()
    local other_buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(other_buf, vim.fn.tempname() .. "-other-tab.txt")
    buffers[#buffers + 1] = other_buf
    vim.api.nvim_win_set_buf(0, other_buf)
    vim.api.nvim_set_current_tabpage(original_tab)
    open("fB")
    assert.equals("Scope Buffers", picker.prompt_title)
    assert.is_not_nil(mapping("i", "<C-d>"))
    assert.is_truthy(mapping("i", "<C-d>").desc:find("Close buffers", 1, true))
    assert.is_not_nil(mapping("n", "g?"))
    assert.is_not_nil(mapping("i", "<C-w>"))
    assert.is_truthy(picker.results_title:find("F1", 1, true))
    assert.is_false(vim.bo[other_buf].buflisted)
    vim.bo[other_buf].modified = true
    select_row(other_buf)
    mapping("i", "<C-d>").callback()
    assert.is_true(
      vim.wait(2000, function()
        for index = 1, picker.manager:num_results() do
          if picker.manager:get_entry(index).bufnr == other_buf then
            picker:set_selection(picker:get_row(index))
            return true
          end
        end
        return false
      end, 10),
      "Unsaved buffer from another tab disappeared from the picker"
    )
    assert.is_true(vim.bo[other_buf].modified)
    vim.bo[other_buf].modified = false
    require("telescope.actions").select_default(prompt)
    assert.equals(other_tab, vim.api.nvim_get_current_tabpage())
    assert.equals(other_buf, vim.api.nvim_get_current_buf())
  end)
end)
