-- Explicit removal commands share the inventory's identity and ownership
-- checks. Revalidate candidates immediately before each destructive action.
local Util = require("config.util")
local Swap = require("config.swap")

return function()
  -- ---------------------------------------------------------------------------
  -- :SwapDelete — remove a swap file without hunting down its on-disk path.
  --
  -- No argument → the swap(s) belonging to the CURRENT buffer. With an
  -- argument → that explicit swap-file path, so a leftover can be cleared
  -- without opening the file it belongs to. (The path is taken literally;
  -- see the note on completion at the command definition below.)
  --
  -- Resolving the current buffer's swap is trickier than it looks:
  -- vim.fn.swapname() returns "" for a buffer that was opened OVER an
  -- existing swap (Edit-anyway / Open-read-only / Recover all leave
  -- swapname empty), which is exactly the crash-leftover case this command
  -- is for. So we don't trust swapname alone — we scan the 'directory'
  -- swap dirs and match each swap's RECORDED file name (swapinfo().fname)
  -- against the buffer's path. That's naming-scheme agnostic (handles the
  -- dir// mangling and .swo/.swn collision generations) and cross-platform.
  --
  -- Deleting a swap is destructive, so we ALWAYS: (1) show the exact
  -- path(s) and what we know about each, (2) require a confirm() that
  -- defaults to Cancel, and (3) flatly refuse any swap a DIFFERENT live
  -- Nvim is actively using — that instance needs it, and removing it
  -- invites the very clobbering the guard exists to prevent. Deleting THIS
  -- session's own swap, or a genuine crash leftover, is allowed.
  -- ---------------------------------------------------------------------------
  vim.api.nvim_create_user_command("SwapDelete", function(cmd)
    local targets
    if cmd.args ~= "" then
      -- Keep the % separators from dir// mangling and any $NAME literal.
      local path = Util.literal_path(Util.expand_home(cmd.args))
      if not path or cmd.args:match("/$") or cmd.args:match("/%.$") then
        vim.notify("SwapDelete: cannot resolve a swap file at that path", vim.log.levels.WARN)
        return
      end
      -- Prevent :p from interpreting a literal ~name as another user's home.
      if path:sub(1, 1) == "~" then path = "./" .. path end
      targets = { vim.fn.fnamemodify(path, ":p") }
    else
      local path = vim.api.nvim_buf_get_name(0)
      if path == "" then
        vim.notify("SwapDelete: this buffer has no file name.", vim.log.levels.INFO)
        return
      end
      targets = Swap.swaps_for(path)
      -- swapname() can still name one the scan missed (e.g. a swap dir not
      -- in 'directory'), and the scan skips the unreadable swap the guard
      -- opened this buffer over; fold them in.
      -- ("%": like bufname(), swapname(0) means the alternate buffer.)
      local hint = vim.b.swap_unreadable
      local unreadable = type(hint) == "table"
        and hint.file == path
        and Swap.same_swap_file(hint.stat, vim.uv.fs_lstat(hint.path))
      for _, sn in ipairs({ vim.fn.swapname("%"), unreadable and hint.path or "" }) do
        if sn ~= "" and vim.uv.fs_stat(sn) and not vim.tbl_contains(targets, sn) then
          targets[#targets + 1] = sn
        end
      end
    end

    -- Classify each existing swap. Foreign-live → refuse. This session's
    -- OWN active swap is not a leftover, so no-arg mode leaves it in place
    -- (it is cleaned on exit anyway, and it is the buffer's live crash
    -- protection); an explicit path still deletes it if that is what the
    -- user pointed at.
    --
    -- An explicit path is only taken if it IS a swap: a regular file (not
    -- a link or folder) named *.sw? with a header swapinfo() can read. An
    -- unreadable one needs the bang, so a mistyped path can't delete an
    -- ordinary file. No-arg targets come from the scan, swapname() or the
    -- guard, which already know them to be swaps.
    local explicit = cmd.args ~= ""
    local mypid, deletable, lines, own_skipped = vim.fn.getpid(), {}, {}, {}
    local stats = {}
    for _, swap in ipairs(targets) do
      local st = vim.uv.fs_lstat(swap)
      local info = st and st.type == "file" and vim.fn.swapinfo(swap) or {}
      local refuse
      if not st then
        refuse = explicit and "no such file"
      elseif st.type ~= "file" then
        refuse = ("not a regular file (%s)"):format(st.type)
      elseif not vim.fs.basename(swap):match("%.sw[a-z]$") then
        refuse = "not a swap file name (*.swp, *.swo, …)"
      elseif info.error and explicit and not cmd.bang then
        refuse = ("unreadable as a swap file (%s); :SwapDelete! %s deletes it anyway"):format(
          info.error,
          swap
        )
      elseif not info.error and not Swap.local_swap_host(info) and not (explicit and cmd.bang) then
        refuse = ("owner on %s cannot be checked here; verify that editor is closed, then use :SwapDelete! %s"):format(
          Swap.swap_host(info),
          swap
        )
      end
      if refuse then
        vim.notify(("SwapDelete: refusing\n  %s\n%s"):format(swap, refuse), vim.log.levels.WARN)
      elseif st then
        stats[swap] = st
        local pid = (type(info.pid) == "number") and info.pid or 0
        local local_host = Swap.local_swap_host(info)
        local own = local_host and pid > 0 and pid == mypid
        local live_other = not own and Swap.live_owner(info)
        if live_other then
          vim.notify(
            ("SwapDelete: skipping — in use by another running Neovim (pid %d):\n  %s\nClose that instance first."):format(
              pid,
              swap
            ),
            vim.log.levels.WARN
          )
        elseif own and not explicit then
          own_skipped[#own_skipped + 1] = swap
        else
          deletable[#deletable + 1] = swap
          lines[#lines + 1] = info.error and ("  %s\n    (unreadable: %s)"):format(swap, info.error)
            or ("  %s\n    Original file: %s\n    (%s; %s)"):format(
              swap,
              vim.fn.strtrans(info.fname or "unknown"),
              not local_host and ("owner on " .. Swap.swap_host(info) .. "; liveness UNKNOWN")
                or (own and "owned by THIS Neovim session" or "crash leftover / no live owner"),
              info.dirty == 1 and "HAS unsaved changes (will be lost)" or "no unsaved changes"
            )
        end
      end
    end

    if #deletable == 0 then
      if #own_skipped > 0 then
        vim.notify(
          ("SwapDelete: no leftover swap for this buffer — only this session's own active swap, left in place (auto-removed on exit):\n  %s"):format(
            table.concat(own_skipped, "\n  ")
          ),
          vim.log.levels.INFO
        )
      else
        vim.notify("SwapDelete: no swap file to delete for this buffer.", vim.log.levels.INFO)
      end
      return
    end

    local choice = vim.fn.confirm(
      ("Delete %d swap file%s?\n%s"):format(
        #deletable,
        #deletable == 1 and "" or "s",
        table.concat(lines, "\n")
      ),
      "&Delete\n&Cancel",
      2,
      "Question"
    )
    if choice ~= 1 then
      vim.notify("SwapDelete: cancelled.", vim.log.levels.INFO)
      return
    end

    local removed = 0
    for _, swap in ipairs(deletable) do
      -- Re-check right before deleting: the confirm() may have sat open
      -- while the path was replaced.
      local st, before = vim.uv.fs_lstat(swap), stats[swap]
      local ok, err = false, "changed since it was checked; not deleted"
      if Swap.same_swap_file(before, st) then
        local info = vim.fn.swapinfo(swap)
        local owner = Swap.live_owner(info)
        -- vim.uv.fs_unlink reports failure by RETURNING nil, err (it does
        -- not throw), so the return value is checked — a pcall would see
        -- every failure as success.
        if not Swap.same_swap_file(st, vim.uv.fs_lstat(swap)) then
          err = "changed while its header was checked; not deleted"
        elseif
          not info.error
          and not Swap.local_swap_host(info)
          and not (explicit and cmd.bang)
        then
          err = "owner is on another or unknown host; not deleted"
        elseif owner and owner ~= mypid then
          err = "now in use by another running Neovim; not deleted"
        else
          ok, err = vim.uv.fs_unlink(swap)
        end
      end
      if ok then
        removed = removed + 1
      else
        vim.notify(
          ("SwapDelete: failed to remove\n  %s\n%s"):format(swap, tostring(err)),
          vim.log.levels.ERROR
        )
      end
    end
    if removed > 0 then
      vim.notify(
        ("SwapDelete: removed %d swap file%s."):format(removed, removed == 1 and "" or "s"),
        vim.log.levels.INFO
      )
    end
  end, {
    nargs = "?",
    bang = true,
    -- No complete="file": file completion makes Nvim expand '%' (and '#')
    -- in the argument to the current file name BEFORE the callback runs,
    -- which shreds swap paths — they are ALL '%' from the dir// mangling.
    desc = "Delete the swap file(s) for the current buffer (or a given swap path; ! for an unreadable one), with confirmation",
  })

  -- -------------------------------------------------------------------------
  -- :SwapClean — review every swap in the 'directory' dirs and delete the
  -- leftovers that can't hold lost work: no live owner and no unsaved
  -- changes, or empty and over a minute old (the guard's rule). Kept and
  -- listed: swaps of running Neovims, swaps WITH unsaved changes (recover
  -- them first) and non-empty unreadable ones. "."-relative entries in
  -- 'directory' are per edited file and can't be scanned here.
  -- -------------------------------------------------------------------------
  vim.api.nvim_create_user_command("SwapClean", function()
    local list, dirs = Swap.inventory()
    local delete, keep = {}, {}
    local stats = {}
    for _, s in ipairs(list) do
      if s.kind == "remote" then
        keep[#keep + 1] = ("  %s\n    owner on %s; liveness unknown here"):format(
          s.fname or s.swap,
          Swap.swap_host(s)
        )
      elseif s.kind == "live" then
        keep[#keep + 1] = ("  %s\n    in use by a running Neovim (pid %d)"):format(
          s.fname or s.swap,
          s.pid
        )
      elseif s.kind == "empty" then
        delete[#delete + 1] = { s.swap, ("  %s\n    empty"):format(s.swap) }
      elseif s.kind == "unreadable" then
        keep[#keep + 1] = ("  %s\n    unreadable (%s): check it, then :SwapDelete! <path>"):format(
          s.swap,
          s.error
        )
      elseif s.kind == "dirty" then
        keep[#keep + 1] = ("  %s\n    HAS unsaved changes: open the file and Recover\n    swap: %s"):format(
          s.fname or "?",
          s.swap
        )
      elseif s.kind == "clean" then
        delete[#delete + 1] = { s.swap, ("  %s\n    no unsaved changes"):format(s.fname or s.swap) }
      end
    end
    for _, d in ipairs(delete) do
      stats[d[1]] = vim.uv.fs_lstat(d[1])
    end

    local function block(title, lines)
      if #lines == 0 then return "" end
      local shown = vim.list_slice(lines, 1, 8)
      if #lines > 8 then shown[#shown + 1] = ("  … and %d more"):format(#lines - 8) end
      return ("%s (%d):\n%s\n"):format(title, #lines, table.concat(shown, "\n"))
    end
    local kept = block("Kept", keep)

    if #delete == 0 then
      local where = table.concat(dirs, ", ")
      vim.notify(
        #keep == 0 and ("SwapClean: no leftover swap files in " .. where .. ".")
          or ("SwapClean: nothing safe to delete in " .. where .. ".\n" .. kept),
        vim.log.levels.INFO
      )
      return
    end

    local choice = vim.fn.confirm(block(
      "Delete",
      vim.tbl_map(function(d)
        return d[2]
      end, delete)
    ) .. kept, ("&Delete %d\n&Cancel"):format(#delete), 2, "Question")
    if choice ~= 1 then
      vim.notify("SwapClean: cancelled.", vim.log.levels.INFO)
      return
    end
    local removed, failed = 0, {}
    for _, d in ipairs(delete) do
      local path = d[1]
      local st = vim.uv.fs_lstat(path)
      local ok, err = false, "changed since it was checked; not deleted"
      if Swap.same_swap_file(stats[path], st) then
        local info = vim.fn.swapinfo(path)
        -- A path may have become active or dirty without being replaced.
        -- Unknown/corrupt headers are safe to remove only for the original
        -- empty-and-old case, never after a formerly clean swap changed.
        local empty = info.error and st.size == 0 and os.time() - st.mtime.sec > 60
        local eligible = not Swap.live_owner(info)
          and (empty or (not info.error and Swap.local_swap_host(info) and info.dirty == 0))
        -- Header decoding and owner probes can race an in-place rewrite or
        -- replacement too. Recheck after them, immediately before unlink.
        if not Swap.same_swap_file(st, vim.uv.fs_lstat(path)) then
          err = "changed while its header was checked; not deleted"
        elseif eligible then
          ok, err = vim.uv.fs_unlink(path)
        else
          err = "now active, dirty or unreadable; not deleted"
        end
      end
      if ok then
        removed = removed + 1
      else
        failed[#failed + 1] = ("  %s: %s"):format(d[1], tostring(err))
      end
    end
    vim.notify(
      ("SwapClean: removed %d swap file%s.%s"):format(
        removed,
        removed == 1 and "" or "s",
        #failed > 0 and ("\nFailed:\n" .. table.concat(failed, "\n")) or ""
      ),
      #failed > 0 and vim.log.levels.WARN or vim.log.levels.INFO
    )
  end, { desc = "Review all swap files and delete the leftovers that hold no unsaved work" })
end
