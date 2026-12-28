-- The standalone suite and native Windows fixture run without Lazy. Fetch the
-- same revision into a separate cache so neither can modify a user's plugins.
return function(repo)
  -- All standalone callers run in disposable editors. Isolate the subsequent
  -- diff and upstream test suite too, even when the cache was already warm.
  dofile(repo .. "/tests/fixtures/editor_environment.lua")(vim.env)
  local lock = vim.json.decode(table.concat(vim.fn.readfile(repo .. "/lazy-lock.json"), "\n"))
  local revision = lock["scoper-lua"].commit
  assert(#revision == 40 and revision:match("^%x+$"), "invalid scoper-lua lock entry")
  -- This bootstrap bypasses Lazy, including in the native clangd job.
  -- Fail before looking up a cache if the shipped revision disagrees.
  local spec = dofile(repo .. "/lua/plugins/scoper.lua")[1]
  assert(
    spec[1] == "abhi-k9/scoper-lua" and spec.commit == revision,
    "Scoper spec and lock disagree"
  )
  local install = vim.fn.stdpath("cache") .. "/config-tests/scoper-lua-" .. revision
  local function ready(path)
    local head = path .. "/.git/HEAD"
    return vim.fn.filereadable(head) == 1
      and vim.fn.readfile(head, "", 1)[1] == revision
      and vim.fn.filereadable(path .. "/tests/run.lua") == 1
      and vim.fn.filereadable(path .. "/lua/scoper/init.lua") == 1
      and vim.fn.filereadable(path .. "/plugin/scoper.lua") == 1
  end
  if vim.uv.fs_lstat(install) then
    assert(
      ready(install),
      "incomplete Scoper cache: " .. install .. "; remove it when no tests are running"
    )
    return install
  end

  assert(vim.env.NVIM_OFFLINE ~= "1", "Missing offline Scoper cache: " .. install)

  -- Publish a complete checkout atomically. Leave another runner's work alone.
  local staging = install .. ".tmp-" .. vim.fn.getpid() .. "-" .. vim.uv.hrtime()
  local git = dofile(repo .. "/lua/config/install_git.lua")
  local ok, failure = xpcall(function()
    local out, success = git({
      "git",
      "clone",
      "--no-checkout",
      "https://github.com/abhi-k9/scoper-lua",
      staging,
    })
    if success then
      out, success = git({ "git", "-C", staging, "checkout", "--detach", revision })
    end
    local published, err
    if success and ready(staging) and not vim.uv.fs_lstat(install) then
      published, err = vim.uv.fs_rename(staging, install)
    end
    if not published and not ready(install) then
      error("cannot install Scoper: " .. (err or (out ~= "" and out) or "incomplete checkout"))
    end
  end, debug.traceback)
  -- Only our private staging directory belongs to this attempt, even
  -- when a filesystem operation throws or another process publishes first.
  vim.fn.delete(staging, "rf")
  if not ok then error(failure) end
  return install
end
