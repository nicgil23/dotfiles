-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here

-- Auto-read files modified externally (without 200ms CursorHold/CursorHoldI polling)
vim.opt.autoread = true
local autoread_group = vim.api.nvim_create_augroup("external_autoread", { clear = true })
vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter" }, {
  group = autoread_group,
  pattern = "*",
  callback = function()
    if vim.fn.mode() ~= "c" and vim.bo.buftype == "" then
      vim.cmd("checktime")
    end
  end,
})

-- Quitar retardo al pulsar la tecla líder (Espacio)
vim.opt.timeoutlen = 150

-- Indentación de 4 espacios
vim.opt.tabstop = 4
vim.opt.shiftwidth = 4
vim.opt.softtabstop = 4
vim.opt.expandtab = true

-- Idiomas del corrector ortográfico (Español e Inglés)
vim.opt.spelllang = { "es", "en" }



