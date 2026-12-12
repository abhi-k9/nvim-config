-- Handle SwapExists during file opening. Explicit removal is registered
-- separately and never bypasses its confirmation on a guard decision.
local Swap = require("config.swap")
local augroup = require("config.util").augroup

-- ---------------------------------------------------------------------------
-- SwapExists: make swap collisions livable now that 'swapfile' is on.
--
--   * Owner process still RUNNING (probed with uv.kill(pid, 0), which works
--     on Windows too): the file is open in another live Neovim. Open it
--     read-only ("o") and say how to take over (:e!).
--   * Owner DEAD: a crash leftover — recover vs delete is the user's call,
--     so show a concise one-line confirm() instead of the ~17-line E325
--     wall.
--   * Swap UNREADABLE (empty, cut short, from an incompatible Vim): an
--     empty one older than a minute holds nothing and is deleted; any other
--     is left alone and the file opens read-only, with a notice naming the
--     swap. Never the stock prompt: inside a session restore its E325 is an
--     error that aborts the restore.
--   * A different USER's swap always gets the stock prompt.
--
-- This REPLACES core's handler (augroup "nvim.swapfile"), which answers a
-- live same-user owner with "e" (edit anyway) — i.e. no protection against
-- two instances clobbering each other, the reason swap is on at all.
--
-- `vim.g.swap_guard = false` / :SwapGuardToggle (read at event time)
-- restores exactly what Neovim would do: "e" + W325 warning for a live
-- owner, the stock prompt for leftovers and unreadable swaps. Notifications
-- are scheduled because the buffer isn't usable yet when SwapExists fires.
-- ---------------------------------------------------------------------------
-- Default ON; `== nil` so an explicit false set earlier is respected.
if vim.g.swap_guard == nil then vim.g.swap_guard = true end

pcall(vim.api.nvim_del_augroup_by_name, "nvim.swapfile")
vim.api.nvim_create_autocmd("SwapExists", {
  group = augroup("swap_collision"),
  callback = function(args)
    local swap = vim.v.swapname
    local before = vim.uv.fs_lstat(swap)
    local info = vim.fn.swapinfo(swap)
    local user = vim.uv.os_get_passwd().username
    local iswin = vim.fn.has("win32") == 1

    -- A DIFFERENT user's swap on a shared file: we shouldn't presume. Fall
    -- back to Vim's stock prompt untouched, in BOTH guard modes. (Same-user
    -- check mirrors core's; Windows swaps don't record a comparable user,
    -- hence the has("win32") exemption, as core also does it.)
    if not info.error and not iswin and info.user and info.user ~= user then return end

    -- Unreadable swap: swapinfo() knows no owner, state or file name. Guard
    -- OFF → stock prompt. Guard ON → never the stock prompt, which a
    -- session restore can't survive. An empty swap more than a minute old
    -- holds nothing, and no Nvim is still creating it: delete it. Anything
    -- else might hold something, so keep it and open read-only; remember
    -- it for :SwapDelete, whose scan can't match a swap it can't read.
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
          ("%s: its swap file can't be read (%s) — opened READ-ONLY.\n:SwapDelete removes the swap, then :e! to edit.\n  %s"):format(
            file,
            info.error,
            swap
          ),
          vim.log.levels.WARN
        )
      end)
      return
    end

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

    -- Is a LIVE process holding this swap right now? A pid must be a real
    -- positive number before probing: Lua treats 0 as truthy and
    -- uv.kill(0, 0) signals the caller's OWN process group (always
    -- "succeeds"), so a swap recording pid 0 would masquerade as live.
    -- A recorded positive PID can also outlive its editor or be reused by
    -- another process; the probe establishes process existence, not identity.
    -- Signal 0 checks existence
    -- without signaling, and libuv implements it on Windows too.
    local live = Swap.live_owner(info)

    if live then
      -- Another live Nvim owns the swap (two instances on one file).
      if vim.g.swap_guard == false then
        -- Guard OFF → faithful replica of core's deleted default:
        -- edit anyway, one-line warning.
        vim.v.swapchoice = "e"
        vim.schedule(function()
          vim.notify(
            ("W325: Ignoring swapfile from Nvim process %d"):format(info.pid),
            vim.log.levels.WARN
          )
        end)
        return
      end
      -- Guard ON (default) → protect: open read-only, explain, and say
      -- how to take over.
      vim.v.swapchoice = "o"
      local pid, file = info.pid, vim.fn.fnamemodify(args.file, ":t")
      vim.schedule(function()
        vim.notify(
          ("%s is open in another Neovim (pid %d) — opened READ-ONLY here.\nClose it there, then :e! to take over."):format(
            file,
            pid
          ),
          vim.log.levels.WARN
        )
      end)
      return
    end

    -- No live owner → crash leftover. Recover-vs-delete is a real decision
    -- about possibly-unsaved work, so we never decide it silently. Guard
    -- OFF reproduces stock Nvim exactly (empty swapchoice → the full E325
    -- recovery prompt). Guard ON offers the SAME choices as a single-line
    -- confirm() instead of the ~17-line ATTENTION block — which is the
    -- "tons of messages" pile-up when several crash-leftover files open at
    -- once. confirm() is synchronous, exactly what SwapExists needs (the
    -- choice must be made before the open proceeds), and it renders fine
    -- this early, unlike nvim-notify.
    if vim.g.swap_guard == false then return end
    local file = vim.fn.fnamemodify(args.file, ":t")
    -- The default button follows the swap's state: Delete when it holds no
    -- unsaved changes; Open read-only when the file on disk was written
    -- after the swap (recovering would replay older text over newer
    -- edits); otherwise Recover. Esc/0 → "q" (quit): never edit or delete
    -- on an accidental dismiss.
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

-- Runtime toggle. Affects the NEXT file open that hits a collision;
-- already-open read-only buffers stay read-only until you :e! them
-- (flipping a flag should not silently promote existing buffers to
-- writable — take-over stays an explicit act).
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
