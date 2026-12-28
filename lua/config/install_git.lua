-- Git runs editors and hooks with paths pointing into the caller's repository.
-- In particular, clone and checkout both write GIT_INDEX_FILE. Filter only the
-- child environment so editor Git commands still see the real commit index.
return function(argv)
  local env = vim.fn.environ()
  for _, name in ipairs({
    "GIT_CONFIG", -- conflicts with the migration check's explicit --local
    "GIT_DIR",
    "GIT_COMMON_DIR",
    "GIT_WORK_TREE",
    "GIT_IMPLICIT_WORK_TREE",
    "GIT_INDEX_FILE",
    "GIT_OBJECT_DIRECTORY",
    "GIT_ALTERNATE_OBJECT_DIRECTORIES",
    "GIT_PREFIX",
    "GIT_GRAFT_FILE",
    "GIT_SHALLOW_FILE",
    "GIT_REPLACE_REF_BASE",
    "GIT_QUARANTINE_PATH",
    "GIT_NAMESPACE",
  }) do
    env[name] = nil
  end
  -- Keep SSH, credential helpers, TLS, proxies and command-line Git config.
  local ok, result = pcall(function()
    return vim.system(argv, { clear_env = true, env = env, text = true }):wait()
  end)
  if not ok then return tostring(result), false end
  -- Migration compares Git's stdout with exact revisions and remote URLs.
  -- Diagnostics such as GIT_TRACE go to stderr even on successful reads.
  if result.code == 0 and result.signal == 0 then return result.stdout or "", true end
  return (result.stdout or "") .. (result.stderr or ""), false
end
