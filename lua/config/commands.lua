-- Register commands before Lazy starts. Resolve each implementation only
-- when the user runs it, so core help and workspace inspection still work
-- when optional plugins are missing.
vim.api.nvim_create_user_command("FormatInfo", function()
  require("config.format_info").show()
end, { desc = "Inspect formatters, save policy and LSP fallback for this file" })
vim.api.nvim_create_user_command("WorkspaceInfo", function()
  require("config.workspace").show()
end, { desc = "Inspect roots, scope, tools, formatting, recovery and debugging" })
vim.api.nvim_create_user_command("ConfigHelp", function(opts)
  require("config.guides").show(opts.args)
end, {
  nargs = "*",
  complete = function(prefix)
    return require("config.guides").complete(prefix)
  end,
  desc = "Read a workflow guide or open a documented plugin help tag",
})
vim.api.nvim_create_user_command("ConfigValidate", function()
  require("config.settings_report").show(nil, true)
end, { desc = "Check loaded local settings and matching project overrides" })
vim.api.nvim_create_user_command("ConfigInfo", function(opts)
  require("config.settings_report").show(opts.args)
end, {
  nargs = "?",
  complete = function(prefix)
    return require("config.settings_report").complete(prefix)
  end,
  desc = "Inspect settings, defaults and project precedence",
})
vim.api.nvim_create_user_command("DapLaunch", function()
  require("config.dap_launch").choose()
end, { desc = "Choose a debug launch with setup details" })
vim.api.nvim_create_user_command("DapLaunchInfo", function()
  require("config.dap_launch").info()
end, { desc = "Inspect launch settings without starting a session" })
vim.api.nvim_create_user_command("DapEditLaunch", function()
  require("config.dap_launch").edit()
end, { desc = "Open the configured launch file in a split" })
vim.api.nvim_create_user_command("ImageOpen", function(opts)
  require("config.images").open(opts.fargs[1], opts.bang)
end, {
  nargs = "?",
  complete = "file",
  bang = true,
  desc = "Open local image; ! requests the system viewer",
})

vim.api.nvim_create_user_command("ScoperMarkersToggle", function()
  require("config.scoper_explorer").toggle()
end, { desc = "Toggle explorer scope markers for this editor" })

vim.api.nvim_create_user_command("ScoperFilterToggle", function()
  require("config.scoper_explorer").toggle_filter()
end, { desc = "Toggle explorer included-minus-excluded view for this editor" })

vim.api.nvim_create_user_command("DiagnosticDump", function(cmd)
  require("config.diagnostics").dump({ raw = cmd.bang })
end, {
  bang = true,
  desc = "Write a diagnostic snapshot to stdpath('log') (! = DAP config unredacted)",
})

vim.api.nvim_create_user_command("DiagnosticShare", function()
  require("config.diagnostics").share()
end, { desc = "Write a local diagnostic summary for review before sharing" })
