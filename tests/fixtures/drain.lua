-- Place a sentinel behind callbacks already queued with vim.schedule.
-- For timers, nested work or another process, wait for the actual result.
return function(timeout_ms)
  local done = false
  vim.schedule(function()
    done = true
  end)
  assert(
    vim.wait(timeout_ms or 1000, function()
      return done
    end, 1),
    "scheduled test sentinel did not run"
  )
end
