describe("literal terminal working directories", function()
  local spec, old_toggle, calls

  before_each(function()
    spec = dofile(vim.fn.getcwd() .. "/lua/plugins/terminal.lua")[1]
    local tt = require("toggleterm")
    old_toggle, calls = tt.toggle, {}
    tt.toggle = function(count, size, dir, direction)
      calls[#calls + 1] = { count = count, size = size, dir = dir, direction = direction }
    end
  end)

  after_each(function()
    require("toggleterm").toggle = old_toggle
  end)

  it("passes relative cwd through every configured shell mapping", function()
    local shell_keys = { "<C-\\>", "<leader>tt", "<leader>th", "<leader>tv" }
    for _, key in ipairs(spec.keys) do
      if vim.tbl_contains(shell_keys, key[1]) then key[2]() end
    end
    assert.equals(4, #calls)
    assert.same(
      { "float", "float", "horizontal", "vertical" },
      vim.tbl_map(function(call)
        assert.equals(".", call.dir)
        return call.direction
      end, calls)
    )
    assert.is_false(spec.opts.autochdir)
  end)
end)

describe("real POSIX shell literal cwd", function()
  local shell_it = vim.fn.has("win32") == 0 and it or pending
  local base, literal, previous, previous_env, previous_shell, original_terms
  local terminals

  before_each(function()
    require("lazy.core.loader").load("toggleterm.nvim", { cmd = "spec" })
    terminals = require("toggleterm.terminal")
    previous, previous_env, previous_shell = vim.fn.getcwd(), vim.env.NVIM_TERM_LITERAL, vim.o.shell
    original_terms = {}
    for _, term in ipairs(terminals.get_all(true)) do
      original_terms[term] = true
    end
    base = vim.fn.tempname()
    literal = base .. "/$NVIM_TERM_LITERAL"
    vim.fn.mkdir(literal, "p")
    vim.fn.mkdir(base .. "/expanded", "p")
    vim.env.NVIM_TERM_LITERAL = "expanded"
    vim.o.shell = "/bin/sh"
  end)

  after_each(function()
    for _, term in ipairs(terminals.get_all(true)) do
      if not original_terms[term] then
        -- Let each fixture shell exit before wiping its terminal buffer. An
        -- interactive descendant can otherwise keep headless Neovim alive.
        if term.exit_code == nil then
          term:write("exit")
          assert.is_true(
            vim.wait(3000, function()
              return term.exit_code ~= nil
            end),
            "fixture shell did not exit"
          )
        end
        term:shutdown()
      end
    end
    vim.o.shell, vim.env.NVIM_TERM_LITERAL = previous_shell, previous_env
    assert(vim.uv.chdir(previous))
    vim.api.nvim_set_current_dir(".")
    vim.fn.delete(base, "rf")
  end)

  local function capture(local_dir)
    -- Passing the absolute path to :cd expands $NAME before Toggleterm even
    -- sees it. Establish a real literal cwd, then set the public '.' scope.
    assert(vim.uv.chdir(literal))
    if local_dir then
      vim.cmd.lcd(".")
    else
      vim.api.nvim_set_current_dir(".")
    end
    assert.equals(literal, vim.fn.getcwd())
    local output, done = base .. "/cwd.txt", false
    local term = terminals.Terminal:new({
      cmd = "pwd > " .. vim.fn.shellescape(output),
      dir = ".",
      direction = "horizontal",
      close_on_exit = false,
      on_exit = function()
        done = true
      end,
    })
    term:open()
    assert.is_true(
      vim.wait(3000, function()
        return done
      end),
      "shell did not exit"
    )
    local actual = vim.fn.readfile(output)[1]
    assert.equals(vim.uv.fs_realpath(literal), vim.uv.fs_realpath(actual))
  end

  shell_it("spawns in a literal global cwd rather than its environment expansion", function()
    capture(false)
  end)

  shell_it("spawns in a literal window-local cwd", function()
    capture(true)
  end)

  shell_it("keeps shell number one available when LazyGit is opened first", function()
    local executable = base .. "/lazygit"
    vim.fn.writefile({ "#!/bin/sh", "exec /bin/sh" }, executable)
    assert(vim.uv.fs_chmod(executable, 448))
    local path = vim.env.PATH
    vim.env.PATH = base .. ":" .. path
    local spec = dofile("lua/plugins/terminal.lua")[1]
    local ok, err = pcall(function()
      for _, key in ipairs(spec.keys) do
        if key[1] == "<leader>tg" then key[2]() end
      end
    end)
    vim.env.PATH = path
    assert.is_true(ok, tostring(err))
    local created = vim.tbl_filter(function(term)
      return not original_terms[term]
    end, terminals.get_all(true))
    assert.equals(1, #created)
    local git = created[1]
    assert.is_true(git.hidden)
    git:close()
    require("toggleterm").toggle(1, nil, ".", "horizontal")
    local shell = terminals.get(1)
    assert.is_table(shell)
    assert.is_not.equal(git.job_id, shell.job_id)
  end)

  shell_it("keeps a running terminal's directory when reopened from another project", function()
    assert(vim.uv.chdir(literal))
    vim.api.nvim_set_current_dir(".")
    local term = terminals.Terminal:new({ dir = ".", direction = "horizontal" })
    term:open()
    local job, buffer = term.job_id, term.bufnr
    term:close()
    vim.api.nvim_set_current_dir(base .. "/expanded")
    vim.env.NVIM_TERM_LITERAL = "changed-after-launch"
    term:open()
    assert.equals(job, term.job_id)
    assert.equals(buffer, term.bufnr)
    local output = base .. "/persisted.txt"
    term:send('printf "%s\\n" "$PWD" "$NVIM_TERM_LITERAL" > ' .. vim.fn.shellescape(output))
    assert.is_true(vim.wait(3000, function()
      return vim.fn.filereadable(output) == 1 and #vim.fn.readfile(output) == 2
    end))
    assert.equals(vim.uv.fs_realpath(literal), vim.uv.fs_realpath(vim.fn.readfile(output)[1]))
    assert.equals("expanded", vim.fn.readfile(output)[2])
  end)
end)
