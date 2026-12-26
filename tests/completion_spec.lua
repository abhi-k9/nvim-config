describe("Blink completion mappings", function()
  it("keeps ordinary Lua completion available when LazyDev is absent", function()
    require("lazy").load({ plugins = { "blink.cmp" } })
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_call(buf, function()
      vim.bo.filetype = "lua"
      local sources = require("blink.cmp.sources.lib")
      local available = sources.get_enabled_provider_ids("default")
      local loaded = package.loaded.lazydev
      package.loaded.lazydev = nil
      local ok, absent = pcall(sources.get_enabled_provider_ids, "default")
      package.loaded.lazydev = loaded
      assert.is_true(ok)
      assert.is_true(vim.tbl_contains(available, "lazydev"))
      assert.is_false(vim.tbl_contains(absent, "lazydev"))
      assert.is_true(vim.tbl_contains(absent, "lsp"))
    end)
    vim.api.nvim_buf_delete(buf, { force = true })
  end)
  it("passes shell argument completion through to the native command line", function()
    require("lazy").load({ plugins = { "blink.cmp" } })
    assert.is_true(vim.wait(2000, function()
      return (vim.fn.maparg("<Tab>", "c", false, true).desc or ""):find("blink", 1, true) ~= nil
    end))
    -- The headless runner has no interactive idle loop.
    vim.api.nvim_exec_autocmds("SafeState", { group = "user_blink_labels" })
    local help = table.concat(require("config.keymap_picker").help_lines(), "\n")
    for key, direction in pairs({ ["<Tab>"] = "next", ["<S-Tab>"] = "previous" }) do
      local label = "blink.cmp: Complete or select " .. direction .. " suggestion"
      local map = vim.fn.maparg(key, "c", false, true)
      assert.equals(label, map.desc)
      assert.equals(1, map.expr)
      assert.is_truthy(help:find(label, 1, true))
    end
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile({}, dir .. "/candidate.txt")
    local lines = {}
    vim.keymap.set("c", "<F12>", function()
      lines[#lines + 1] = vim.fn.getcmdline()
      return "<C-c>"
    end, { expr = true })
    local path = vim.fn.fnameescape(dir .. "/candidate")
    for _, key in ipairs({ "<Tab>", "<S-Tab>" }) do
      local keys = ":!echo " .. path .. key .. "<F12>"
      vim.api.nvim_feedkeys(vim.keycode(keys), "xt", false)
    end
    vim.keymap.del("c", "<F12>")
    vim.fn.delete(dir, "rf")
    assert.equals(2, #lines)
    for _, line in ipairs(lines) do
      assert.is_truthy(line:find("candidate.txt", 1, true), line)
    end
  end)
end)

describe("Blink native expansion", function()
  it("keeps a custom expander and leaves unsupported mirrored defaults alone", function()
    local spec = dofile("lua/plugins/completion.lua")[1]
    local blink = require("blink.cmp")
    local setup, expand = blink.setup, vim.snippet.expand
    local calls = {}
    local ok, err = pcall(function()
      blink.setup = function() end
      local opts = { snippets = { preset = "default", expand = expand } }
      spec.config({}, opts)
      assert.equals(expand, opts.snippets.expand)
      opts.snippets.expand = nil
      spec.config({}, opts)
      vim.snippet.expand = function(text)
        table.insert(calls, text)
        error("snippet parsing failed")
      end
      for _, body in ipairs({
        "${1:value ${2:inner}} $2",
        "${1:value ${2:inner}} ${2}",
        "${1:value ${2:inner}} ${2:mirror}",
        "${1:value ${2:inner}} ${2|first,second|}",
        "${1:value ${2:inner}} ${3:other ${2:inner}}",
        "${1:value ${0:last}}",
      }) do
        calls = {}
        assert.has_error(function()
          opts.snippets.expand(body)
        end)
        assert.same({ body }, calls)
      end

      -- Tabstop 20 is independent of 2. Only the single-use inner
      -- placeholder can safely become plain text in a parsing retry.
      local body = "${1:value ${2:inner}} $20"
      calls = {}
      assert.has_error(function()
        opts.snippets.expand(body)
      end)
      assert.same({ body, "${1:value inner} $20" }, calls)
    end)
    blink.setup, vim.snippet.expand = setup, expand
    assert.is_true(ok, tostring(err))
  end)
end)
