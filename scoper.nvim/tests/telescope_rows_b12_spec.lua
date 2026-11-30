local Pickers = require("scoper.pickers")
local State = require("scoper.state")
local Path = require("scoper.path")

describe("Telescope scope filtering", function()
  local ctx
  before_each(function()
    local cwd = Path.normalize(vim.fn.tempname())
    ctx = {
      cwd = cwd,
      in_scope = State.build_matcher({ include = { "src" }, exclude = { "src/skip" } }, cwd),
    }
  end)
  it("filters standard file and grep rows without requesting their lazy path", function()
    for _, find in ipairs({ true, false }) do
      local probes = 0
      local function factory()
        return function(filename)
          return setmetatable({ filename = filename }, {
            __index = function(_, key)
              if key == "path" then
                probes = probes + 1
                return Path.absolute(filename, ctx.cwd)
              end
            end,
          })
        end
      end
      local wrap = Pickers._telescope_entry_maker(ctx, factory, {}, find)
      for i = 1, 256 do
        local dir = i % 2 == 0 and "keep" or "skip"
        local filename = ("src/%s/%d"):format(dir, i)
        local entry = wrap(filename)
        if i % 2 == 0 then
          assert.equals(filename, entry.filename)
        else
          assert.is_nil(entry)
        end
      end
      assert.equals(0, probes)
    end
  end)

  it("honors a custom entry's path over its display filename, including nil drops", function()
    local item = { path = "src/keep/file", filename = "other" }
    local function custom(line)
      if line == "keep" then return item end
      if line == "skip" then return { path = "src/skip/file", filename = "src/keep/file" } end
    end
    for _, opts in ipairs({ { entry_maker = custom }, { entry_index = { path = function() end } } }) do
      local wrap = Pickers._telescope_entry_maker(ctx, function()
        return custom
      end, opts, true)
      assert.is_true(rawequal(item, wrap("keep")))
      assert.is_nil(wrap("skip"))
      assert.is_nil(wrap("drop"))
    end
  end)
end)
