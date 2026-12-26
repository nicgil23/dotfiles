-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua

-- Dynamically reload mini.base16 palette when receiving SIGUSR1 from Matugen
vim.api.nvim_create_autocmd("Signal", {
  pattern = "SIGUSR1",
  callback = function()
    vim.schedule(function()
      if _G.ApplyMatugenTheme and _G.ApplyMatugenTheme(true) then
        vim.notify("Colorscheme reloaded from Matugen!", vim.log.levels.INFO)
      end
    end)
  end,
})
