-- Rotate the LSP log at startup, before this editor starts any servers.
-- Keep one previous log for diagnosing the last session with :DiagnosticDump.
-- A second editor may keep writing to the renamed file on Unix. Windows
-- can refuse the rename while another editor has the log open.
do
  local limit = require("config.settings").limit("retention.log_max_bytes", 20 * 1024 * 1024)
  if limit == false then return end
  -- Load only the log module so startup can rotate the file without
  -- initializing the full LSP client.
  local log = require("vim.lsp.log").get_filename()
  local st = vim.uv.fs_lstat(log)
  if st and st.type == "file" and st.size > limit then
    -- Rename directly so a failure leaves the previous .old file intact.
    local ok = vim.uv.fs_rename(log, log .. ".old")
    if ok then
      -- Wait until the UI is ready to display the message.
      vim.schedule(function()
        vim.notify(
          ("Rotated LSP log (%.0f MiB) → lsp.log.old"):format(st.size / 1024 / 1024),
          vim.log.levels.INFO
        )
      end)
    end
  end
end
