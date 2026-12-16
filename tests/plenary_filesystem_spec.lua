-- Use the shipped Telescope and Plenary revisions together. A correct
-- preview requires both entry construction and async I/O to agree on a file.
describe("Telescope filesystem paths", function()
  local root, buffer

  before_each(function()
    require("lazy").load({ plugins = { "telescope.nvim" } })
    root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/src", "p")
    vim.fn.writefile({ "original" }, root .. "/src/demo.txt")
    buffer = vim.api.nvim_create_buf(false, true)
  end)

  after_each(function()
    if vim.api.nvim_buf_is_valid(buffer) then vim.api.nvim_buf_delete(buffer, { force = true }) end
    vim.fn.delete(root, "rf")
  end)

  local function entry_path(relative)
    local entry = require("telescope.make_entry").gen_from_file({ cwd = root })(relative)
    return assert(require("telescope.from_entry").path(entry, true, false))
  end

  local function preview(path)
    local done = false
    require("telescope.previewers.buffer_previewer").file_maker(path, buffer, {
      preview = { treesitter = false },
      callback = function()
        done = true
      end,
    })
    assert.is_true(
      vim.wait(5000, function()
        return done
      end, 10),
      "Telescope preview did not complete"
    )
    return vim.api.nvim_buf_get_lines(buffer, 0, -1, false)
  end

  it("previews literal punctuation from a relative file entry", function()
    local name = "src/[demo]%+.txt"
    vim.fn.writefile({ "literal" }, root .. "/" .. name)
    assert.same({ "literal" }, preview(entry_path(name)))
  end)

  local posix_it = vim.fn.has("win32") == 0 and it or pending
  posix_it(
    "keeps the parent of the symlink target for both entry paths and direct previews",
    function()
      vim.fn.mkdir(root .. "/other/build", "p")
      vim.fn.mkdir(root .. "/other/src", "p")
      local expected = root .. "/other/src/demo.txt"
      vim.fn.writefile({ "through link" }, expected)
      assert(vim.uv.fs_symlink("other/build", root .. "/alias"))
      local relative = "alias/../src/demo.txt"
      assert.same({ "through link" }, preview(root .. "/" .. relative))
      local path = entry_path(relative)
      assert.equals(vim.uv.fs_realpath(expected), vim.uv.fs_realpath(path))
      assert.same({ "through link" }, preview(path))
      assert.same({ "original" }, vim.fn.readfile(root .. "/src/demo.txt"))
    end
  )
end)
