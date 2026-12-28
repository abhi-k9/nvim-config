-- Register the explicit swap removal commands. config.swap inventories
-- files and config.autocmds.swap handles collisions as files open. Both
-- commands here default to Cancel and check ownership again after confirmation.
local Util = require("config.util")
local Swap = require("config.swap")

return function()
  -- ---------------------------------------------------------------------------
  -- With a path, :SwapDelete targets one named swap. Without a path, it
  -- looks for leftovers belonging to the current file. swapname() may
  -- report our new .swo instead of the crashed editor's .swp. Match
  -- generations by the original filename in each header.
  -- ---------------------------------------------------------------------------
  vim.api.nvim_create_user_command("SwapDelete", function(cmd)
    local targets, active, unreadable
    local stats, own_skipped = {}, {}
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
      targets = Swap.swaps_for(path, stats)
      -- The active path can be outside the scanned directories. Never
      -- infer a deletion target from swapname(), even if the file moved.
      active = vim.fn.swapname("%")
      if active ~= "" and vim.uv.fs_lstat(active) and not vim.tbl_contains(targets, active) then
        own_skipped[#own_skipped + 1] = active
      end
      -- Only the guard can associate an unreadable header with this file.
      local hint = vim.b.swap_unreadable
      if
        type(hint) == "table"
        and hint.file == path
        and hint.path ~= active
        and not vim.tbl_contains(targets, hint.path)
      then
        unreadable = hint
        targets[#targets + 1] = hint.path
      end
    end

    -- Protect our own active swap unless the user names it explicitly.
    -- A named unreadable swap or a swap from an unknown or remote host
    -- requires both a path and !. Even then, refuse a swap in use by
    -- another local process. Show any unsaved changes before asking.
    local explicit = cmd.args ~= ""
    local mypid, deletable, lines = vim.fn.getpid(), {}, {}
    for _, swap in ipairs(targets) do
      local st = vim.uv.fs_lstat(swap)
      local info = st and st.type == "file" and vim.fn.swapinfo(swap) or {}
      local scanned = stats[swap]
      local refuse
      if not st then
        refuse = explicit and "no such file"
      elseif st.type ~= "file" then
        refuse = ("not a regular file (%s)"):format(st.type)
      elseif not vim.fs.basename(swap):match("%.sw[a-z]$") then
        refuse = "not a swap file name (*.swp, *.swo, …)"
      elseif
        scanned
        and (not Swap.same_swap_file(scanned.stat, st) or not vim.deep_equal(scanned.header, info))
      then
        refuse = "swap changed during discovery"
      elseif
        unreadable
        and unreadable.path == swap
        and (not info.error or not Swap.same_swap_file(unreadable.stat, st))
      then
        refuse = "the guard's unreadable swap has changed"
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
        stats[swap] = { stat = st, header = info }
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
        elseif (own or swap == active) and not explicit then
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
      -- Another editor may have changed this file during confirmation.
      local st, before = vim.uv.fs_lstat(swap), stats[swap]
      local ok, err = false, "changed since it was checked; not deleted"
      if Swap.same_swap_file(before.stat, st) then
        local info = vim.fn.swapinfo(swap)
        local owner = Swap.live_owner(info)
        -- Reject changes during the probe before acquiring the entry.
        if not Swap.same_swap_file(st, vim.uv.fs_lstat(swap)) then
          err = "changed while its header was checked; not deleted"
        elseif not vim.deep_equal(before.header, info) then
          err = "header changed after confirmation; not deleted"
        elseif
          not info.error
          and not Swap.local_swap_host(info)
          and not (explicit and cmd.bang)
        then
          err = "owner is on another or unknown host; not deleted"
        elseif owner and owner ~= mypid then
          err = "now in use by another running Neovim; not deleted"
        else
          ok, err = require("config.swap_ownership").remove(swap, st, info)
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
    -- File completion would expand % and # before this callback runs.
    -- Paths from a swap directory ending in // use literal % separators.
    desc = "Confirm swap removal for this buffer or path (! allows remote or unreadable paths, never bypasses ownership)",
  })

  -- -------------------------------------------------------------------------
  -- Offer only clean local leftovers and empty swaps over a minute old.
  -- Keep unreadable data and swaps whose owner may still be running.
  -- The inventory skips file-relative directories such as ./swap because
  -- there is no single source file for this scan.
  -- -------------------------------------------------------------------------
  vim.api.nvim_create_user_command("SwapClean", function()
    local stats = {}
    local list, dirs, interrupted = Swap.inventory(stats)
    local delete, keep = {}, {}
    for _, dir in ipairs(interrupted) do
      keep[#keep + 1] = "  Active or interrupted cleanup. Check for recovery data in " .. dir
    end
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
      if Swap.same_swap_file(stats[path].stat, st) then
        local info = vim.fn.swapinfo(path)
        -- A path may have become active or dirty without being replaced.
        -- Unknown/corrupt headers are safe to remove only for the original
        -- empty-and-old case, never after a formerly clean swap changed.
        local empty = info.error and st.size == 0 and os.time() - st.mtime.sec > 60
        local eligible = not Swap.live_owner(info)
          and (empty or (not info.error and Swap.local_swap_host(info) and info.dirty == 0))
        -- This check avoids disturbing an already changed file. The
        -- ownership module verifies the file it actually acquired.
        if not Swap.same_swap_file(st, vim.uv.fs_lstat(path)) then
          err = "changed while its header was checked; not deleted"
        elseif not eligible then
          err = "now active, dirty or unreadable; not deleted"
        elseif not vim.deep_equal(stats[path].header, info) then
          err = "header changed after confirmation; not deleted"
        else
          ok, err = require("config.swap_ownership").remove(path, st, info)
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
  end, { desc = "Review clean local and old empty swaps, keeping changed or unclaimable entries" })
end
