-- Global keymaps (non-plugin specific)
-- Leader remains Space (set in lua/config/options.lua)

-- Save file with Ctrl+s (Normal & Insert modes)
-- vim.keymap.set({ "n", "i" }, "<C-s>", "<cmd>w<cr>", { silent = true, desc = "Save file" })

-- Window navigation with Ctrl+h/j/k/l (replaces default Ctrl+w prefix)
vim.keymap.set("n", "<C-h>", "<cmd>wincmd h<cr>", { silent = true, desc = "Move to left window" })
vim.keymap.set("n", "<C-j>", "<cmd>wincmd j<cr>", { silent = true, desc = "Move to lower window" })
vim.keymap.set("n", "<C-k>", "<cmd>wincmd k<cr>", { silent = true, desc = "Move to upper window" })
vim.keymap.set("n", "<C-l>", "<cmd>wincmd l<cr>", { silent = true, desc = "Move to right window" })
