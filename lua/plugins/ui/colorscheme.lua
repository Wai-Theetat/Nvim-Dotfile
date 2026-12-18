return {
  "ellisonleao/gruvbox.nvim",
  priority = 1000,
  lazy = false,
  config = function()
    vim.o.background = "dark"

    require("gruvbox").setup({
      contrast = "hard",
      transparent_mode = true,
      overrides = {
        -- Match Alacritty primary foreground (#d5c4a1) & selection (#504945)
        Normal = { fg = "#d5c4a1", bg = "NONE" },
        NormalNC = { fg = "#d5c4a1", bg = "NONE" },
        Visual = { bg = "#504945" },
        SignColumn = { bg = "NONE" },
        NormalFloat = { fg = "#d5c4a1", bg = "#1d2021" },
        FloatBorder = { fg = "#665c54", bg = "#1d2021" },
        Pmenu = { fg = "#d5c4a1", bg = "#1d2021" },
        PmenuSel = { fg = "#fbf1c7", bg = "#504945", bold = true },
        BlinkCmpMenu = { fg = "#d5c4a1", bg = "#1d2021" },
        BlinkCmpMenuBorder = { fg = "#665c54", bg = "#1d2021" },
        BlinkCmpMenuSelection = { fg = "#fbf1c7", bg = "#504945", bold = true },
        BlinkCmpDoc = { fg = "#d5c4a1", bg = "#1d2021" },
        BlinkCmpDocBorder = { fg = "#665c54", bg = "#1d2021" },
      },
    })

    vim.cmd.colorscheme("gruvbox")
  end,
}
