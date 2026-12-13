-- Read the current settings on each call, before Lazy merges overrides.
-- Tests can exercise either installer without loading clients or formatters.
local specs = {}
for _, spec in ipairs(dofile("lua/plugins/mason.lua")) do
  specs[spec[1]] = spec
end
return {
  mason = assert(specs["mason-org/mason.nvim"]),
  servers = assert(specs["mason-org/mason-lspconfig.nvim"]),
  tools = assert(specs["abhi-k9/mason-tool-installer.nvim"]),
}
