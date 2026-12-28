-- grug-far previews replacements in an editable buffer. config.search
-- chooses the project search root and validates it for the active engine.
-- The current-file mapping below supplies its own path.

local function open(prefills)
  local opts = require("config.search").replace_options(prefills)
  if opts then require("grug-far").open(opts) end
end

return {
  "MagicDuck/grug-far.nvim",
  cmd = { "GrugFar" },
  keys = {
    -- Normal mode starts a fresh search. The Visual binding below prefills
    -- the selection. Mode "x" leaves snippet placeholders in Select mode alone.
    {
      "<leader>sr",
      function()
        open()
      end,
      desc = "Search/Replace (project)",
    },

    -- 'iskeyword' determines which characters <cword> captures.
    -- The search engine still interprets expressions in the result.
    {
      "<leader>sw",
      function()
        open({ search = vim.fn.expand("<cword>") })
      end,
      desc = "Search/Replace word under cursor",
    },

    -- Restrict the search to one saved file using the Paths field.
    {
      "<leader>sf",
      function()
        local path = vim.api.nvim_buf_get_name(0)
        if vim.bo.buftype ~= "" or path == "" or vim.fn.filereadable(path) == 0 then
          vim.notify("Current-file search requires a saved file buffer", vim.log.levels.WARN)
          return
        end
        -- The Paths input splits newlines and trims its trailing whitespace.
        if path:find("[\r\n]") or path:find("%s$") then
          vim.notify(
            "Current-file search cannot preserve a filename with newlines or trailing whitespace",
            vim.log.levels.WARN
          )
          return
        end
        -- grug-far expands $NAME during normalization. Even an unset
        -- variable can acquire a value before a deferred replacement runs.
        if path:find("%$[%w_]+") then
          vim.notify(
            "Current-file search cannot preserve literal $NAME in a file name",
            vim.log.levels.WARN
          )
          return
        end
        -- The pinned parser also expands cwd before making this file
        -- relative. ripgrep would run in the unexpanded directory.
        if vim.fn.getcwd():find("%$[%w_]+") then
          vim.notify(
            "Current-file search cannot preserve literal $NAME in the working directory. "
              .. "Change directory before opening grug-far.",
            vim.log.levels.WARN
          )
          return
        end
        -- The Paths parser understands backslash-escaped spaces and keeps
        -- quotes literally. Use an absolute path because a one-character
        -- prefill can be dropped, which would search the entire directory.
        path = path:gsub(" ", "\\ ")
        require("grug-far").open({ prefills = { paths = path } })
      end,
      desc = "Search/Replace (current file)",
    },

    -- grug-far reads the live selection when invoked in Visual mode.
    {
      "<leader>sr",
      function()
        open()
      end,
      mode = "x",
      desc = "Search/Replace selection",
    },
  },
  -- grug-far prefixes its buffer actions with <localleader> (backslash
  -- by default). Press g? in the search buffer for the current bindings.
  opts = {},
  -- Jump to file headers using their highlight marks. Looking for a
  -- blank line is ambiguous because a search result can itself be empty.
  init = function()
    vim.api.nvim_create_autocmd("FileType", {
      group = require("config.util").augroup("grugfar_file_nav"),
      pattern = "grug-far",
      callback = function(ev)
        local function jump_file_header(backward)
          local row = vim.api.nvim_win_get_cursor(0)[1] - 1
          local marks = vim.api.nvim_buf_get_extmarks(
            ev.buf,
            -1,
            { row, 0 },
            backward and 0 or -1,
            {
              details = true,
              type = "highlight",
            }
          )
          for _, mark in ipairs(marks) do
            local details = mark[4]
            if
              mark[2] ~= row
              and not details.invalid
              and details.hl_group == "GrugFarResultsPath"
            then
              vim.api.nvim_win_set_cursor(0, { mark[2] + 1, 0 })
              return
            end
          end
        end
        vim.keymap.set("n", "]f", function()
          jump_file_header(false)
        end, { buf = ev.buf, desc = "Next file header (grug-far)" })
        vim.keymap.set("n", "[f", function()
          jump_file_header(true)
        end, { buf = ev.buf, desc = "Previous file header (grug-far)" })
      end,
    })
  end,
}
