-- Leader key (must be set before loading plugins)
vim.g.mapleader = " "

-- Line numbers
vim.opt.number = true
vim.opt.relativenumber = true

-- Tabs & Indentation (real Tab characters displayed at 4 spaces wide)
vim.opt.tabstop = 4
vim.opt.shiftwidth = 4
vim.opt.softtabstop = 0
vim.opt.expandtab = false
vim.g.python_recommended_style = 0
vim.g.rust_recommended_style = 0

-- Search
vim.opt.ignorecase = true
vim.opt.smartcase = true

-- Appearance & Usability
vim.opt.termguicolors = true
vim.opt.clipboard = "unnamedplus" -- Use system clipboard
