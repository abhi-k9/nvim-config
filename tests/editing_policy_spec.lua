local settings = require("config.settings")

describe("editing policies", function()
  local buf, ambient
  before_each(function()
    settings.reset()
    ambient = vim.api.nvim_get_current_buf()
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "keep trailing space  " })
    vim.bo[buf].filetype = "text"
  end)
  after_each(function()
    settings.reset()
    if vim.api.nvim_buf_is_valid(ambient) then vim.api.nvim_set_current_buf(ambient) end
    if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_delete(buf, { force = true }) end
  end)

  local function trim(bufnr)
    vim.api.nvim_exec_autocmds("BufWritePre", { group = "user_trim_whitespace", buf = bufnr })
  end

  it("trims past a long non-trailing whitespace run below the big-file threshold", function()
    local indented = string.rep(" ", 128000) .. "x"
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { indented, "end \t", "\t", "  keep" })
    trim(buf)
    assert.are.same(
      { indented, "end", "", "  keep" },
      vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    )
  end)

  it("writes through malformed JSON trim lists and preserves Markdown hard breaks", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local path, prefs = dir .. "/draft.md", dir .. "/local.json"
    local notify, warnings = vim.notify, 0
    vim.notify = function(message)
      if message:find("editing.trim_skip_filetypes", 1, true) then warnings = warnings + 1 end
    end
    local ok, err = pcall(function()
      vim.api.nvim_buf_set_name(buf, path)
      vim.api.nvim_set_current_buf(buf)
      vim.bo.filetype = "markdown"
      for _, value in ipairs({ "null", '"markdown"', "{}", "[1]" }) do
        vim.fn.writefile({ '{"editing":{"trim_skip_filetypes":' .. value .. "}}" }, prefs)
        assert.is_true(settings.load(prefs))
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { value .. "  " })
        vim.cmd("silent write")
        assert.same({ value .. "  " }, vim.fn.readfile(path))
      end
      assert.equals(1, warnings)
      vim.fn.writefile({ '{"editing":{"trim_skip_filetypes":[]}}' }, prefs)
      assert.is_true(settings.load(prefs))
      vim.cmd("silent write")
      assert.same({ "[1]" }, vim.fn.readfile(path))
    end)
    vim.notify = notify
    vim.fn.delete(dir, "rf")
    assert.is_true(ok, tostring(err))
  end)

  it("keeps the original text on disk for failed and non-boolean trim callbacks", function()
    local path = vim.fn.tempname()
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_buf_set_name(buf, path)
    local ok, err = pcall(function()
      for _, result in ipairs({ "false", 0, vim.NIL, "throw" }) do
        settings.configure({
          editing = {
            trim_whitespace = function()
              if result == "throw" then error("fixture") end
              return result
            end,
          },
        })
        vim.cmd("silent write")
        assert.same({ "keep trailing space  " }, vim.fn.readfile(path))
      end
    end)
    vim.fn.delete(path)
    assert.is_true(ok, tostring(err))
  end)

  it("creates directories for range writes and appends without trimming the source", function()
    local root = vim.fn.tempname()
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "one  ", "two", "three" })
    local ok, err = pcall(function()
      vim.cmd("silent 1,2write " .. vim.fn.fnameescape(root .. "/copy/range.txt"))
      vim.cmd("silent 2,3write! >> " .. vim.fn.fnameescape(root .. "/append/part.txt"))
      assert.same({ "one  ", "two" }, vim.fn.readfile(root .. "/copy/range.txt"))
      assert.same({ "two", "three" }, vim.fn.readfile(root .. "/append/part.txt"))
      assert.equals("one  ", vim.fn.getline(1))
    end)
    vim.fn.delete(root, "rf")
    assert.is_true(ok, tostring(err))
  end)

  it("never sends a Visual Block selection to whole-buffer formatting", function()
    vim.api.nvim_set_current_buf(buf)
    local conform = require("conform")
    local format, calls = conform.format, 0
    conform.format = function()
      calls = calls + 1
    end
    local ok, err = pcall(function()
      vim.api.nvim_feedkeys(vim.keycode("gg0<C-v>ll<leader>cf"), "mx", false)
      assert.equals(0, calls)
      assert.equals(vim.keycode("<C-v>"), vim.fn.mode())
      vim.api.nvim_feedkeys(vim.keycode("<Esc>V<leader>cf"), "mx", false)
      assert.equals(1, calls)
    end)
    conform.format = format
    vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "mx", false)
    assert.is_true(ok, tostring(err))
  end)

  it("honors a disabled trim policy", function()
    settings.configure({ editing = { trim_whitespace = false } })
    trim(buf)
    assert.are.same({ "keep trailing space  " }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  end)

  it("evaluates the predicate with the written buffer and preserves ambient content", function()
    local called
    settings.configure({
      editing = {
        trim_whitespace = function(written)
          called = written
          return true
        end,
      },
    })
    local before = vim.api.nvim_buf_get_lines(ambient, 0, -1, false)
    trim(buf)
    assert.are.equal(buf, called)
    assert.are.same({ "keep trailing space" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    assert.are.same(before, vim.api.nvim_buf_get_lines(ambient, 0, -1, false))
    assert.are.equal(ambient, vim.api.nvim_get_current_buf())
  end)

  it("supports custom exceptions and an empty exception list", function()
    settings.configure({ editing = { trim_skip_filetypes = { "text" } } })
    trim(buf)
    assert.are.same({ "keep trailing space  " }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    settings.configure({ editing = { trim_skip_filetypes = {} } })
    trim(buf)
    assert.are.same({ "keep trailing space" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  end)

  it("keeps EditorConfig and buffer safety guards above the trim policy", function()
    settings.configure({ editing = { trim_skip_filetypes = {} } })
    vim.b[buf].editorconfig = { trim_trailing_whitespace = false }
    trim(buf)
    vim.b[buf].editorconfig = nil
    vim.bo[buf].readonly = true
    trim(buf)
    vim.bo[buf].readonly = false
    vim.bo[buf].binary = true
    trim(buf)
    vim.bo[buf].binary = false
    vim.b[buf].big_file = true
    trim(buf)
    vim.b[buf].big_file = nil
    vim.bo[buf].filetype = "diff"
    trim(buf)
    assert.are.same({ "keep trailing space  " }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  end)

  it("uses the public context API for comment strings", function()
    vim.api.nvim_set_current_buf(buf)
    vim.bo.filetype = "lua"
    local name = "ts_context_commentstring"
    local previous = package.loaded[name]
    package.loaded[name] = {
      calculate_commentstring = function()
        return "context %s"
      end,
    }
    local ok, value = pcall(vim.filetype.get_option, "lua", "commentstring")
    package.loaded[name] = previous
    assert.is_true(ok, tostring(value))
    assert.equals("context %s", value)
  end)

  it("keeps unrelated filetype lookups and large files on the native fallback", function()
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "int n;" })
    vim.bo.filetype = "c"
    vim.treesitter.get_parser():parse()
    assert.equals("// %s", vim.filetype.get_option("c", "commentstring"))
    assert.equals("-- %s", vim.filetype.get_option("lua", "commentstring"))
    vim.b.big_file = true
    assert.equals(
      vim.api.nvim_get_option_value("commentstring", { filetype = "c" }),
      vim.filetype.get_option("c", "commentstring")
    )
  end)

  it("falls back to the filetype comment option when the context plugin is missing", function()
    vim.api.nvim_set_current_buf(buf)
    vim.bo.filetype = "lua"
    local name = "ts_context_commentstring"
    local loaded, preload = package.loaded[name], package.preload[name]
    package.loaded[name] = nil
    package.preload[name] = function()
      error("context plugin unavailable")
    end
    local ok, value = pcall(vim.filetype.get_option, "lua", "commentstring")
    package.loaded[name], package.preload[name] = loaded, preload
    assert.is_true(ok, tostring(value))
    assert.equals("-- %s", value)
  end)

  it("leaves comment continuation to the filetype when requested", function()
    settings.configure({ editing = { continue_comments = true } })
    vim.bo[buf].formatoptions = "croq"
    vim.api.nvim_exec_autocmds("FileType", { group = "user_formatoptions", buf = buf })
    assert.are.equal("croq", vim.bo[buf].formatoptions)
    settings.configure({ editing = { continue_comments = false } })
    vim.api.nvim_exec_autocmds("FileType", { group = "user_formatoptions", buf = buf })
    assert.are.equal("q", vim.bo[buf].formatoptions)
  end)

  it("respects an existing literal < mapping and removes its own when leaving prose", function()
    vim.api.nvim_set_current_buf(buf)
    settings.configure({ editing = { prose_undo = { chars = { "<" } } } })
    vim.keymap.set("i", "<lt>", "custom", { buf = buf })
    vim.bo.filetype = "markdown"
    assert.equals("custom", vim.fn.maparg("<lt>", "i"))
    vim.keymap.del("i", "<lt>", { buf = buf })
    vim.bo.filetype = "text"
    assert.equals("Undo break after <", vim.fn.maparg("<lt>", "i", false, true).desc)
    vim.bo.filetype = "lua"
    assert.equals("", vim.fn.maparg("<lt>", "i"))
  end)

  it("removes only owned prose maps when the policy changes", function()
    vim.api.nvim_set_current_buf(buf)
    settings.configure({
      editing = { prose_undo = { filetypes = { "text" }, chars = { ",", "!" } } },
    })
    vim.api.nvim_exec_autocmds("FileType", { group = "user_undo_break", buf = buf })
    assert.are.equal("!<c-g>u", vim.fn.maparg("!", "i", false, true).rhs:lower())
    vim.keymap.set("i", ",", "custom", { buf = buf, desc = "user punctuation" })
    settings.configure({ editing = { prose_undo = { enabled = false } } })
    vim.api.nvim_exec_autocmds("FileType", { group = "user_undo_break", buf = buf })
    assert.are.equal("", vim.fn.maparg("!", "i"))
    assert.are.equal("custom", vim.fn.maparg(",", "i"))
  end)
end)

describe("surround keymaps", function()
  it("exposes operator motions on first use and retains the search-distance prompt", function()
    for _, key in ipairs({ "gzf", "gzF" }) do
      assert.is_truthy(vim.fn.maparg(key, "o", false, true).desc)
    end
    local function keys(sequence)
      vim.api.nvim_feedkeys(vim.keycode(sequence), "xt", false)
    end
    keys("gzn<C-u>7<CR>")
    local surround = require("mini.surround")
    assert.equals(7, surround.config.n_lines)
    keys("gzn<Esc>")
    assert.equals(7, surround.config.n_lines)
  end)
end)

describe("automatic parent-directory creation", function()
  local mkdir, calls
  before_each(function()
    mkdir, calls = vim.fn.mkdir, {}
    vim.fn.mkdir = function(path, flags)
      calls[#calls + 1] = { path, flags }
      return 1
    end
  end)
  after_each(function()
    vim.fn.mkdir = mkdir
  end)

  local function prepare_write(path)
    vim.api.nvim_exec_autocmds("BufWritePre", {
      group = "user_auto_mkdir",
      pattern = path,
      modeline = false,
    })
  end

  it("leaves virtual writes to their providers, including punctuation in URI schemes", function()
    for _, scheme in ipairs({ "oil", "git+ssh", "plugin-test", "plugin.view", "file" }) do
      prepare_write(scheme .. "://host/nested/file.txt")
    end
    assert.same({}, calls)
  end)

  it("uses the actual write destination, preserving local paths with URI-like text", function()
    local path = vim.fn.tempname() .. "/dir+name/file.txt"
    prepare_write(path)
    assert.same({ { vim.fn.fnamemodify(path, ":p:h"), "p" } }, calls)
    if vim.fn.has("win32") == 1 then
      calls = {}
      prepare_write([[C:\\new-folder\file.txt]])
      assert.equals(1, #calls)
    end
  end)
end)
