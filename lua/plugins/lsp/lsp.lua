return {
  {
    "mason-org/mason.nvim",
    cmd = "Mason",
    opts = {},
  },
  {
    "mason-org/mason-lspconfig.nvim",
    event = { "BufReadPre", "BufNewFile" },
    dependencies = {
      "mason-org/mason.nvim",
      "neovim/nvim-lspconfig",
      "saghen/blink.cmp",
    },
    config = function()
      local capabilities = require("blink.cmp").get_lsp_capabilities()

      -- Apply blink.cmp capabilities to all LSP servers (Neovim 0.11+ native API)
      vim.lsp.config("*", {
        capabilities = capabilities,
      })

      -- Lua LSP: recognize Neovim `vim` global & index workspace symbols cleanly
      vim.lsp.config("lua_ls", {
        settings = {
          Lua = {
            runtime = { version = "LuaJIT" },
            diagnostics = { globals = { "vim" } },
            workspace = {
              checkThirdParty = false,
            },
          },
        },
      })

      -- C / C++ LSP: enable background indexing for workspace-wide symbol search
      vim.lsp.config("clangd", {
        cmd = { "clangd", "--background-index", "--clang-tidy" },
      })

      -- Rust LSP: full Cargo workspace analysis & clippy checks
      vim.lsp.config("rust_analyzer", {
        settings = {
          ["rust-analyzer"] = {
            cargo = {
              allFeatures = true,
            },
            check = {
              command = "clippy",
            },
          },
        },
      })

      require("mason").setup()
      require("mason-lspconfig").setup({
        -- Install more servers interactively with :Mason, or uncomment below once
        -- their required runtimes (npm, go, cargo, dotnet, etc.) are installed:
        ensure_installed = {
          "lua_ls",          -- Lua
          "clangd",          -- C / C++
          "rust_analyzer",   -- Rust
          -- "omnisharp",     -- C#
          -- "pyright",       -- Python (requires npm)
          -- "gopls",         -- Go (requires go)
          -- "jdtls",         -- Java (requires java)
          -- "jsonls",        -- JSON (requires npm)
          -- "yamlls",        -- YAML (requires npm)
        },
        automatic_enable = true,
      })

      -- Buffer-local LSP keymaps when a server attaches
      vim.api.nvim_create_autocmd("LspAttach", {
        group = vim.api.nvim_create_augroup("UserLspConfig", { clear = true }),
        callback = function(event)
          local map = function(keys, func, desc)
            vim.keymap.set("n", keys, func, { buffer = event.buf, desc = "LSP: " .. desc })
          end

          map("gd", vim.lsp.buf.definition, "Go to definition")
          map("gD", vim.lsp.buf.declaration, "Go to declaration")
          map("gr", vim.lsp.buf.references, "References")
          map("gi", vim.lsp.buf.implementation, "Go to implementation")
          map("K", vim.lsp.buf.hover, "Hover documentation")
          map("<leader>rn", vim.lsp.buf.rename, "Rename symbol")
          map("<leader>ca", vim.lsp.buf.code_action, "Code action")
        end,
      })
    end,
  },
}
