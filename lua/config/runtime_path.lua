-- Called through dofile before require() can find config or Lazy. Return
-- the spelling for ONE runtimepath entry. Keep the original path for Git,
-- the lockfile, file reads and the options passed to lazy.setup().
--
-- Neovim splits this option at commas, then treats directories as globs.
-- For example, "tools [ab]" could silently load modules from "tools a".
return function(path)
  if vim.fn.has("win32") == 1 then
    -- A Windows backslash before [ is a separator. A bracket expression
    -- that matches one opening bracket works without changing separators.
    return (path:gsub("%[", "[[]"):gsub("%$", "[$]"):gsub(",", "\\,"))
  end
  return vim.fn.escape(path, ",[*?{$")
end
