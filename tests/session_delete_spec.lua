describe("auto-session deletion", function()
  local session = require("auto-session")
  local config = require("auto-session.config")
  local root, path, extra, previous, original, delete, picker, state
  local function contents()
    local files = {}
    for _, suffix in ipairs(vim.fn.readdir(root)) do
      files[suffix] = vim.fn.readfile(root .. suffix, "b")
    end
    return files
  end

  before_each(function()
    previous = { config.root_dir, config.auto_save, vim.v.this_session }
    root = vim.fn.tempname() .. " sessions/"
    assert.equals(1, vim.fn.mkdir(root, "p"))
    path, extra = root .. "Example.vim", root .. "Examplex.vim"
    config.root_dir, config.auto_save, vim.v.this_session = root, true, path
    vim.fn.writefile({ "let SessionLoad = 1", "unlet SessionLoad" }, path)
    vim.fn.writefile({ "let g:Example = 1" }, extra)
    vim.fn.writefile({ "sha\nda", "no trailing newline" }, path .. ".shada", "b")
    vim.fn.writefile({ '{"version":1,"views":[]}' }, path .. ".diffview.json")
    original, delete = session.delete_session_file, vim.fn.delete
    state = require("telescope.actions.state")
    picker = state.get_current_picker
  end)

  after_each(function()
    session.delete_session_file, vim.fn.delete, state.get_current_picker = original, delete, picker
    config.root_dir, config.auto_save, vim.v.this_session = unpack(previous)
    vim.fn.delete(root, "rf")
  end)

  it("does not treat another layout's extra commands as a deletable session", function()
    local before = contents()
    assert.is_false(session.delete_session("Examplex"))
    assert.same(before, contents())
  end)

  it("disables autosave for the deleted session and keeps its neighbour", function()
    vim.fn.writefile({ "other" }, root .. "Other.vim")
    assert.is_true(session.delete_session("Example"))
    assert.equals(0, vim.fn.filereadable(path))
    assert.equals(0, vim.fn.filereadable(extra))
    assert.equals(0, vim.fn.filereadable(path .. ".shada"))
    assert.equals(0, vim.fn.filereadable(path .. ".diffview.json"))
    assert.same({ "other" }, vim.fn.readfile(root .. "Other.vim"))
    assert.equals("", vim.v.this_session)
    assert.is_false(config.auto_save)
  end)

  it("does not detach a different active session with the same filename", function()
    local other = vim.fn.tempname() .. "/Example.vim"
    vim.v.this_session = other
    assert.is_true(session.delete_session_file(path, "Example"))
    assert.equals(other, vim.v.this_session)
    assert.is_true(config.auto_save)
  end)

  for _, route in ipairs({ "command", "picker" }) do
    it("keeps every byte and returns false when the main delete fails via " .. route, function()
      local before, result, attempts = contents(), nil, {}
      vim.fn.delete = function(file, ...)
        attempts[#attempts + 1] = vim.fs.basename(file)
        if vim.fs.basename(file) == "Example.vim" then return -1 end
        return delete(file, ...)
      end
      session.delete_session_file = function(...)
        result = original(...)
        return result
      end
      if route == "command" then
        vim.cmd("silent! AutoSession delete Example")
      else
        -- Only replace Telescope's interactive selection, not the actual picker action.
        state.get_current_picker = function()
          return {
            delete_selection = function(_, choose)
              choose({
                path = path,
                display = function()
                  return "Example"
                end,
              })
            end,
          }
        end
        require("auto-session.pickers.telescope_actions").delete_session(0)
      end
      assert.is_false(result)
      assert.same(before, contents())
      assert.same({ "Example.vim" }, attempts)
      assert.equals(path, vim.v.this_session)
      assert.is_true(config.auto_save)
    end)
  end
end)
