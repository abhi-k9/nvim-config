-- Apply to the test editor before loading plugins or spawning children.
-- Standalone probes can instead pass a copy for one subprocess.
-- A fixture sharing the editor can supply a table for teardown.
return function(env, saved)
  for _, name in ipairs({
    "NVIM",
    "VIMINIT",
    "EXINIT",
    "NVIM_LISTEN_ADDRESS",
    "NVIM_RPLUGIN_MANIFEST",
    "SCOPER_STATE_DIR",
    "SCOPER_EXECUTABLE",
    -- Git hooks and editors export repository paths that override even -C.
    -- GIT_CONFIG redirects plain 'git config' writes. Keep transport,
    -- credential helpers and command-line config (including url.*.insteadOf).
    "GIT_CONFIG",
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
    if saved then saved[name] = env[name] or false end
    env[name] = nil
  end
  return env
end
