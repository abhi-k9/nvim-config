-- Use the pinned Scoper observer and real directory commands. Stub only the
-- renderer so the first scan is synchronous and cannot benefit from SafeState.
describe("Scoper project changes during explorer renders", function()
  local root, original, state_dir, renderer, adapter, opts
  before_each(function()
    root = vim.fn.tempname()
    original = vim.fn.getcwd(-1, -1)
    state_dir = vim.env.SCOPER_STATE_DIR
    vim.env.SCOPER_STATE_DIR = root .. "/state"
    renderer = package.loaded["neo-tree.ui.renderer"]
    adapter = dofile("lua/config/scoper_explorer.lua")
    opts = {
      filesystem = {
        components = {
          name = function()
            return { text = "project" }
          end,
        },
      },
    }
  end)
  after_each(function()
    adapter.setup(opts, false)
    package.loaded["neo-tree.ui.renderer"] = renderer
    vim.env.SCOPER_STATE_DIR = state_dir
    vim.cmd.cd(vim.fn.fnameescape(original))
    vim.fn.delete(root, "rf")
  end)

  it("observes a promoted tab directory before reusing either project's decisions", function()
    local function project(name)
      local dir = root .. "/" .. name
      vim.fn.mkdir(dir, "p")
      for _, file in ipairs({ "one", "two" }) do
        vim.fn.writefile({ file }, dir .. "/" .. file)
      end
      vim.cmd.cd(vim.fn.fnameescape(dir))
      vim.cmd.ScoperAdd(name)
      if not require("scoper").snapshot().enabled then vim.cmd.ScoperToggle() end
      return vim.fn.getcwd(-1, -1)
    end
    local second, first = project("two"), project("one")
    local view = {
      show_nodes = function(items)
        return items
      end,
    }
    package.loaded["neo-tree.ui.renderer"] = view
    adapter.configure(opts, true, true)
    local function files(dir)
      local rows = view.show_nodes({
        { type = "file", path = dir .. "/one" },
        { type = "file", path = dir .. "/two" },
      }, { name = "filesystem", path = dir })
      return vim.tbl_map(function(row)
        return vim.fs.basename(row.path)
      end, rows)
    end
    assert.same({ "one" }, files(first))
    vim.cmd.tcd(vim.fn.fnameescape(second))
    assert.same({ "one" }, files(first))
    assert.same({ "one", "two" }, files(second))
    vim.cmd.cd(vim.fn.fnameescape(second))
    assert.same({ "two" }, files(second))
    assert.same({ "one", "two" }, files(first))

    -- A marker-only redraw can bypass show_nodes entirely.
    adapter.configure(opts, true, false)
    local function label(dir)
      local node = {
        type = "directory",
        get_depth = function()
          return 1
        end,
        get_id = function()
          return dir
        end,
      }
      return opts.filesystem.components.name({}, node, { path = dir }).text
    end
    assert.matches("scope: default", label(second))
    vim.cmd.tcd(vim.fn.fnameescape(first))
    vim.cmd.cd(vim.fn.fnameescape(first))
    assert.matches("scope: default", label(first))
    assert.equals("project", label(second))
  end)
end)
