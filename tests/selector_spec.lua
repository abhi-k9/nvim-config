describe("native selection", function()
  it(
    "uses the numbered menu and preserves the original item and index on identical labels",
    function()
      local items = { { id = 1 }, { id = 2 } }
      local choices = {}
      local function select_with(keys)
        vim.api.nvim_feedkeys(vim.keycode(keys), "nt", false)
        vim.ui.select(items, {
          prompt = "Fixture",
          format_item = function()
            return "same"
          end,
        }, function(item, index)
          choices[#choices + 1] = { item, index }
        end)
      end
      select_with("2<CR>")
      select_with("<Esc>")
      assert.same({ { items[2], 2 }, {} }, choices)
      assert.equals(items[2], choices[1][1])
    end
  )

  it("keeps an existing provider through startup and lazy loading", function()
    local result = vim
      .system({
        vim.v.progpath,
        "--headless",
        "--noplugin",
        "-i",
        "NONE",
        "--cmd",
        "lua prior = function() end; vim.ui.select = prior",
        "-u",
        "tests/child_init.lua",
        "-c",
        [[lua
        assert(vim.ui.select == prior)
        require("lazy").load({plugins={"telescope.nvim"}})
        assert(vim.ui.select == prior)
        io.stdout:write("provider retained")
      ]],
        "-c",
        "qa!",
      }, { text = true })
      :wait(10000)
    assert.equals(0, result.signal, result.stderr)
    assert.equals(0, result.code, result.stderr)
    assert.is_truthy(result.stdout:find("provider retained", 1, true), result.stderr)
  end)
end)
