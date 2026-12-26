-- Enable Neovim Lua bytecode loader cache before lazy.nvim
if vim.loader then
  vim.loader.enable()
end

-- bootstrap lazy.nvim, LazyVim and your plugins
require("config.lazy")
