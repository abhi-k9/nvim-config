-- Decide how to open a file when Neovim finds a swap. config.swap reads
-- ownership and file identity. config.swap_commands handles explicit cleanup.
local Swap = require("config.swap")
local augroup = require("config.util").augroup

-- Replace the built-in handler so a live local writer opens read-only
-- by default. Read the guard at each collision so :SwapGuardToggle takes
-- effect without a restart. Set v:swapchoice before returning, then schedule
-- any notification for when the buffer is ready.
if vim.g.swap_guard == nil then vim.g.swap_guard = true end

pcall(vim.api.nvim_del_augroup_by_name, "nvim.swapfile")
vim.api.nvim_create_autocmd("SwapExists", {
  group = augroup("swap_collision"),
  callback = function(args)
    local swap = vim.v.swapname
    local before = vim.uv.fs_lstat(swap)
    local info = vim.fn.swapinfo(swap)
    local iswin = vim.fn.has("win32") == 1

    -- Leave another user's swap to the native prompt. Windows swap headers
    -- lack a comparable username, so this check applies only on Unix.
    if not info.error and not iswin then
      local account = vim.uv.os_get_passwd()
      if not account or not account.username then
        if vim.g.swap_guard == false then return end
        vim.v.swapchoice = "o"
        vim.schedule(function()
          vim.notify("Cannot check the local swap user. Opened READ-ONLY.", vim.log.levels.WARN)
        end)
        return
      end
      if info.user and info.user ~= account.username then return end
    end

    -- An unreadable header can still hide recoverable text. Only discard
    -- an unchanged, empty swap older than a minute. Otherwise open read-only
    -- and keep the path for :SwapDelete, since a later scan cannot identify
    -- the file from its header. A native E325 prompt can abort session restore.
    if info.error then
      if vim.g.swap_guard == false then return end
      local buf = args.buf
      local file = vim.fn.fnamemodify(args.file, ":t")
      if
        before
        and before.size == 0
        and os.time() - before.mtime.sec > 60
        and Swap.same_swap_file(before, vim.uv.fs_lstat(swap))
      then
        vim.v.swapchoice = "d"
        vim.schedule(function()
          vim.notify(("Deleted an empty swap file for %s."):format(file), vim.log.levels.INFO)
        end)
        return
      end
      vim.v.swapchoice = "o"
      vim.b[buf].swap_unreadable =
        { path = swap, file = vim.api.nvim_buf_get_name(buf), stat = before }
      vim.schedule(function()
        vim.notify(
          ("%s: its swap file can't be read (%s) — opened READ-ONLY.\nCheck for recoverable edits before :SwapDelete. Save any draft separately before using :e! to reload.\n  %s"):format(
            file,
            info.error,
            swap
          ),
          vim.log.levels.WARN
        )
      end)
      return
    end

    -- A process ID on another host tells us nothing about local processes.
    if not Swap.local_swap_host(info) then
      if vim.g.swap_guard == false then return end
      vim.v.swapchoice = "o"
      local host = Swap.swap_host(info)
      vim.schedule(function()
        vim.notify(
          ("Swap owner is on %s; its process cannot be checked here — opened READ-ONLY.\nVerify that editor is closed before taking over or deleting its swap."):format(
            host
          ),
          vim.log.levels.WARN
        )
      end)
      return
    end

    -- A reused process ID can look live. Prefer protecting the file
    -- until the user has checked which editor is still running.
    local live = Swap.live_owner(info)

    if live then
      if vim.g.swap_guard == false then
        -- With the guard off, follow Neovim's edit-anyway behavior.
        vim.v.swapchoice = "e"
        vim.schedule(function()
          vim.notify(
            ("W325: Ignoring swapfile from Nvim process %d"):format(info.pid),
            vim.log.levels.WARN
          )
        end)
        return
      end
      vim.v.swapchoice = "o"
      local pid, file = info.pid, vim.fn.fnamemodify(args.file, ":t")
      vim.schedule(function()
        vim.notify(
          ("%s is open in another Neovim (pid %d) — opened READ-ONLY here.\nClose it there. Save any draft here separately before :e! to reload."):format(
            file,
            pid
          ),
          vim.log.levels.WARN
        )
      end)
      return
    end

    -- A previous session may have crashed. Let Neovim prompt when the
    -- guard is off. Otherwise ask now, while SwapExists can still act.
    if vim.g.swap_guard == false then return end
    local file = vim.fn.fnamemodify(args.file, ":t")
    -- Offer recovery for unsaved edits unless the disk file is newer.
    -- A clean swap defaults to Delete. Dismissing the prompt cancels the open.
    local newer = vim.fn.getftime(args.match) > vim.fn.getftime(vim.v.swapname)
    local detail, default
    if info.dirty ~= 1 then
      detail, default = "The swap has no unsaved changes; it is safe to Delete.", 4
    elseif newer then
      detail, default =
        "The swap HAS unsaved changes, but the file on disk is NEWER than the swap.\n"
          .. "Open read-only and compare before you Recover.",
        2
    else
      detail, default = "The swap HAS unsaved changes; Recover to restore them.", 1
    end
    local choice = vim.fn.confirm(
      ("Swap file found for '%s' — a previous edit session may have crashed.\n%s"):format(
        file,
        detail
      ),
      "&Recover\n&Open read-only\n&Edit anyway\n&Delete swap\n&Quit",
      default,
      "Question"
    )
    -- A decision to recover, edit or delete belongs to the swap the user saw.
    -- While confirm was open another editor could have taken over this name.
    if choice == 1 or choice == 3 or choice == 4 then
      local current = vim.fn.swapinfo(swap)
      if
        not vim.deep_equal(info, current) or not Swap.same_swap_file(before, vim.uv.fs_lstat(swap))
      then
        vim.v.swapchoice = "o"
        vim.schedule(function()
          vim.notify(
            file .. ": swap changed during confirmation — opened READ-ONLY.",
            vim.log.levels.WARN
          )
        end)
        return
      end
    end
    vim.v.swapchoice = ({ [1] = "r", [2] = "o", [3] = "e", [4] = "d", [5] = "q" })[choice] or "q"
  end,
})

-- Toggling the guard leaves existing read-only buffers unchanged.
vim.api.nvim_create_user_command("SwapGuardToggle", function()
  vim.g.swap_guard = not vim.g.swap_guard
  vim.notify(
    "Swap collision guard: "
      .. (
        vim.g.swap_guard and "ON — files open in another Neovim load read-only"
        or "OFF — stock Neovim behavior (edit anyway + W325 warning)"
      ),
    vim.log.levels.INFO
  )
end, { desc = "Toggle read-only guard for files open in another Neovim" })

require("config.swap_commands")()
return { inventory = Swap.inventory }
