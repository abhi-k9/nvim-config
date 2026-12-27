-- tests/minimal_init.lua has already loaded the real config. Check startup,
-- plugin pins and duplicate global leader mappings. A shortcut can have
-- different actions in different modes. Compare each mode independently.
--
-- Startup registrations and Lazy key declarations cover different paths.
-- Check both here. Buffer-local mappings, delayed plugin callbacks and
-- overlapping key prefixes need feature-specific tests.

describe("nvim config", function()
  describe("smoke test", function()
    it("loaded options.lua (mapleader is set)", function()
      assert.equals(" ", vim.g.mapleader)
    end)

    it("loaded the plugin manager", function()
      -- Inspect the module startup loaded. Calling require here could hide a missing bootstrap.
      local lazy = assert(package.loaded["lazy"])
      local manager = assert(require("config.plugin_spec").find("lazy.nvim"))
      assert.equals("https://github.com/abhi-k9/lazy.nvim.git", manager.url)
      assert.equals("main", manager.branch)
      assert.is_true(lazy.plugin_state(manager).loaded)
      local file = vim.fs.normalize(debug.getinfo(lazy.setup, "S").source:sub(2))
      assert.equals(vim.fs.normalize(manager.dir .. "/lua/lazy/init.lua"), file)
    end)

    it("matches resolved Git plugins and explicit revisions to the lockfile", function()
      local config = require("lazy.core.config")
      local copy = vim.fs.normalize(config.options.lockfile)
      assert.equals(vim.fs.normalize(vim.fn.stdpath("config") .. "/lazy-lock.json"), copy)
      local source = vim.fs.normalize(vim.fn.getcwd() .. "/lazy-lock.json")
      assert.is_not.equal(source, copy)
      -- Compare with the shipped pins, independently of the runner’s private lockfile.
      local lock = vim.json.decode(table.concat(vim.fn.readfile(source), "\n"))
      for name, plugin in pairs(config.plugins) do
        if not plugin._.is_local then
          local entry = lock[name]
          assert.is_table(entry, name)
          assert.is_string(entry.branch, name)
          assert.is_truthy(entry.branch ~= "" and entry.commit:match("^%x+$"), name)
          assert.equals(40, #entry.commit, name)
          if plugin.commit then assert.equals(plugin.commit, entry.commit, name) end
          if plugin.branch then assert.equals(plugin.branch, entry.branch, name) end
          lock[name] = nil
        end
      end
      -- Lazy retains pins for conditionally disabled plugins on limited hosts.
      for name in pairs(lock) do
        assert.is_truthy(config.spec.disabled[name] or config.spec.ignore_installed[name], name)
      end
    end)

    it("loads the locked Plenary fork with literal HTTP headers", function()
      local plugin = require("lazy.core.config").plugins["plenary.nvim"]
      assert.equals("abhi-k9/plenary.nvim", plugin[1])
      assert.is_string(plugin.commit)
      local args = require("plenary.curl").get("http://127.0.0.1/", {
        dry_run = true,
        literal_headers = { X_TEST = "one", ["X-TEST"] = "two" },
      })
      assert.is_true(vim.tbl_contains(args, "X_TEST: one"))
      assert.is_true(vim.tbl_contains(args, "X-TEST: two"))
    end)

    it("loads auto-session from the locked maintenance fork", function()
      local plugin = require("lazy.core.config").plugins["auto-session"]
      assert.equals("abhi-k9/auto-session", plugin[1])
      assert.equals("main", plugin.branch)
      assert.is_string(plugin.commit)
      local files = vim.api.nvim_get_runtime_file("lua/auto-session/init.lua", true)
      assert.equals(1, #files)
      local loaded = debug.getinfo(require("auto-session").setup, "S").source:sub(2)
      assert.equals(
        vim.uv.fs_realpath(plugin.dir .. "/lua/auto-session/init.lua"),
        vim.uv.fs_realpath(loaded)
      )
      assert.equals(plugin.commit, require("lazy.manage.git").info(plugin.dir).commit)
    end)

    it("keeps Git review on the tested Diffview+ provider during Lazy updates", function()
      local plugin = require("lazy.core.config").plugins["diffview-plus.nvim"]
      assert.equals("dlyongemallo/diffview-plus.nvim", plugin[1])
      assert.is_string(plugin.commit) -- Checked against the shipped lock above.
    end)

    it("provides descriptions for every resolved plugin key binding", function()
      for name, plugin in pairs(require("lazy.core.config").plugins) do
        for _, key in pairs((plugin._.handlers or {}).keys or {}) do
          assert.is_truthy(
            type(key.desc) == "string" and key.desc:find("%S"),
            name .. ": " .. key.lhs
          )
        end
      end
    end)

    it("registered Scoper commands during startup", function()
      assert.equals(2, vim.fn.exists(":ScoperStatus"), "scoper-lua did not load")
    end)
  end)

  -- The duplicate-registration guard. It reads the log that
  -- tests/minimal_init.lua fills by hooking nvim_set_keymap (the single
  -- low-level chokepoint all global maps funnel through) across the synchronous
  -- config load. Two config sites mapping the same <leader> key in the same
  -- mode both appear in that log, so they're caught.
  describe("leader keymap registrations (synchronous config load)", function()
    local log = _G.__config_keymap_registrations

    it("were captured (harness sanity)", function()
      -- If this fails, the spec wasn't run through tests/minimal_init.lua, so
      -- the duplicate check below would be silently meaningless.
      assert.is_table(log)
      assert.is_true(
        #log > 0,
        "no keymap registrations captured — was tests/minimal_init.lua used?"
      )
    end)

    it("contain no duplicate <leader> map within one mode", function()
      local mapleader = vim.g.mapleader or " "
      local function leader_key(lhs)
        if type(lhs) ~= "string" then return nil end
        -- Registrations carry the lhs as written: usually the literal
        -- "<leader>x", occasionally the expanded "<space>x". Normalize both.
        if lhs:sub(1, 8):lower() == "<leader>" then return "<leader>" .. lhs:sub(9) end
        if #mapleader > 0 and lhs:sub(1, #mapleader) == mapleader then
          return "<leader>" .. lhs:sub(#mapleader + 1)
        end
        return nil
      end

      local seen, dupes = {}, {}
      -- Every lazy `keys` entry, as one registration each (mode, lhs).
      local ok_cfg, LazyCfg = pcall(require, "lazy.core.config")
      local lazy_regs = {}
      if ok_cfg and LazyCfg.plugins then
        for name, plugin in pairs(LazyCfg.plugins) do
          local keys = plugin._ and plugin._.handlers and plugin._.handlers.keys or {}
          for _, k in pairs(keys) do
            lazy_regs[#lazy_regs + 1] = { mode = k.mode or "n", lhs = k.lhs, src = name }
          end
        end
      end
      local all = {}
      for _, reg in ipairs(log or {}) do
        if not reg.lazy then all[#all + 1] = reg end
      end
      vim.list_extend(all, lazy_regs)
      for _, reg in ipairs(all) do
        local key = leader_key(reg.lhs)
        if key then
          local id = reg.mode .. "  " .. key
          if seen[id] then
            dupes[#dupes + 1] = id
          else
            seen[id] = true
          end
        end
      end
      assert.are.same(
        {},
        dupes,
        "duplicate <leader> registrations (mode  key): " .. vim.inspect(dupes)
      )
    end)

    it("saw the plugin specs' keys (harness sanity: lazy actually loaded)", function()
      local LazyCfg = require("lazy.core.config")
      assert.is_true(
        vim.tbl_count(LazyCfg.plugins or {}) > 10,
        "lazy.nvim loaded no plugin specs — the suite would test nothing plugin-backed"
      )
    end)
  end)
end)
