-- Run before loading the config or starting any children. Changing XDG
-- roots alone does not stop Neovim sourcing a parent's plugin manifest.
for _, name in ipairs({
  "NVIM",
  "VIMINIT",
  "EXINIT",
  "NVIM_LISTEN_ADDRESS",
  "NVIM_RPLUGIN_MANIFEST",
  "SCOPER_STATE_DIR",
  "SCOPER_EXECUTABLE",
}) do
  vim.env[name] = nil
end
