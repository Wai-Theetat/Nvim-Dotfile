-- Core Neovim configuration (load options before lazy.nvim so mapleader is set)
require("config.options")
require("config.keymaps")
require("config.autocmds")
require("config.miller").setup()
require("config.tabline").setup()
require("config.fuzzy").setup()

-- Plugin manager & modular plugins
require("config.lazy")
