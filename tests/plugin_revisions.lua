-- Check the source lock, never Lazy's writable copy. Run once in the parent
-- before loading cached plugins. Git resolves packed refs and linked worktrees.
return function(lockfile, root)
  local lock = vim.json.decode(table.concat(vim.fn.readfile(lockfile), "\n"))
  local errors, missing = {}, false
  for _, name in ipairs(vim.tbl_keys(lock)) do
    local path = root .. "/" .. name
    local expected = lock[name].commit
    local actual
    if vim.uv.fs_lstat(path) then
      -- Without a .git marker Git could report the parent checkout's HEAD.
      if vim.uv.fs_lstat(path .. "/.git") then
        local result = vim
          .system({ "git", "-C", path, "rev-parse", "HEAD" }, { text = true })
          :wait()
        if result.code == 0 then actual = vim.trim(result.stdout) end
      end
      if actual ~= expected then
        errors[#errors + 1] = ("%s: expected %s, found %s"):format(
          name,
          expected,
          actual or "invalid checkout"
        )
      end
    else
      missing = true
    end
  end
  table.sort(errors)
  return errors, missing
end
