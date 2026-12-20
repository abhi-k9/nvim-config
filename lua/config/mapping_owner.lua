-- Manage temporary shortcuts for one buffer. Call owner.set() on attach
-- and owner.release() on detach. Restore the previous buffer-local binding
-- only if our mapping still occupies the key. Removing it also reveals
-- any global binding that changed while the feature was active.
local M = {}

-- WhichKey installs prefix callbacks in each buffer. Inspect their identity
-- only when the plugin is loaded. A description alone cannot identify one.
function M.actions(maps)
  local wk = package.loaded["which-key"]
  if type(wk) ~= "table" or type(wk.is_trigger) ~= "function" then return maps end
  return vim.tbl_filter(function(map)
    return not wk.is_trigger(map)
  end, maps)
end

-- Compare Neovim's canonical mappings, including the callback and script
-- origin. Two mappings can run the same command and still have different owners.
function M.same(a, b)
  return a.lhsraw == b.lhsraw
    and a.buffer == b.buffer
    and a.rhs == b.rhs
    and a.callback == b.callback
    and a.desc == b.desc
    and a.sid == b.sid
    and a.lnum == b.lnum
    and a.expr == b.expr
    and a.replace_keycodes == b.replace_keycodes
    and a.script == b.script
    and a.noremap == b.noremap
    and a.silent == b.silent
    and a.nowait == b.nowait
end

-- Each owner has one lifetime (for example, one Git attachment). Buffer
-- calls also work for hidden buffers without changing the user's focus.
function M.new(buf, opts)
  opts = opts or {}
  local owned = {}
  local function in_buffer(fn)
    if vim.api.nvim_get_current_buf() == buf then return fn() end
    return vim.api.nvim_buf_call(buf, fn)
  end
  local function set(modes, lhs, rhs, desc, method)
    local added = false
    in_buffer(function()
      for _, mode in ipairs(type(modes) == "table" and modes or { modes }) do
        local key = vim.keycode(lhs)
        owned[mode] = owned[mode] or {}
        if not owned[mode][key] then
          local previous = vim.fn.maparg(lhs, mode, false, true)
          if previous.buffer ~= 1 then previous = nil end
          if not previous or not opts.only_free then
            vim.keymap.set(mode, lhs, rhs, { buf = buf, desc = (opts.prefix or "") .. desc })
            added = true
            owned[mode][key] = {
              previous = previous,
              installed = vim.fn.maparg(lhs, mode, false, true),
              method = method,
            }
          end
        end
      end
    end)
    return added
  end

  local function release(keep)
    if not vim.api.nvim_buf_is_loaded(buf) then return end
    in_buffer(function()
      for mode, bindings in pairs(owned) do
        for key, entry in pairs(bindings) do
          if not keep or not keep(entry.method) then
            bindings[key] = nil
            local lhs = entry.installed.lhs
            if M.same(entry.installed, vim.fn.maparg(lhs, mode, false, true)) then
              vim.keymap.del(mode, lhs, { buf = buf, lhs = true })
              -- Restore just this mode. A previous v-map may now have a
              -- different Select-mode binding alongside our Visual one.
              if entry.previous then vim.fn.mapset(mode, false, entry.previous) end
            end
          end
        end
      end
    end)
  end
  return { set = set, release = release }
end

return M
