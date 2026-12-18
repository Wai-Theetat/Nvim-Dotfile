return {
  "nvim-treesitter/nvim-treesitter",
  branch = "master",
  build = ":TSUpdate",
  config = function()
    require("nvim-treesitter.configs").setup({
      ensure_installed = {
        "lua",
        "vim",
        "vimdoc",
        "markdown",
        "markdown_inline",
        "c",
        "cpp",
        "c_sharp",
        "python",
        "rust",
        "go",
        "java",
        "json",
        "yaml",
      },

      highlight = { enable = true },
    })
  end,
}
