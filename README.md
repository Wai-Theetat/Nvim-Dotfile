# Neovim Configuration

Modular Neovim (`0.11+`) setup with **Gruvbox Dark Hard** transparency (matching Alacritty), a pure-Lua **right-side Miller columns** explorer, a **VSCode-style top workspace tab bar**, manual **`Ctrl+Space` completion**, Tree-sitter highlighting, and LSP support.

## Structure

```text
~/.config/nvim/
├── init.lua                        # Entry point
├── lazy-lock.json                  # Locked plugin commits
├── README.md                       # Usage & keybinding reference
└── lua/
    ├── config/                     # Core non-plugin modules
    │   ├── options.lua             # Leader (Space), indentation, search, clipboard
    │   ├── keymaps.lua             # Global keymaps (save, window navigation)
    │   ├── autocmds.lua            # Global autocommands
    │   ├── miller.lua              # Right-side docked Miller columns (Parent | Current)
    │   ├── tabline.lua             # Top workspace & buffer tab bar
    │   ├── fuzzy.lua               # Pure-Lua fuzzy finder: files + LSP symbols
    │   └── lazy.lua                # lazy.nvim bootstrap + recursive plugin auto-loader
    └── plugins/                    # Auto-discovered plugin specs by category
        ├── editor/
        │   ├── autopairs.lua       # nvim-autopairs (auto-closing (), [], {}, quotes)
        │   └── treesitter.lua      # nvim-treesitter syntax highlighting
        ├── lsp/
        │   ├── completion.lua      # blink.cmp (manual Ctrl+Space suggestions)
        │   └── lsp.lua             # mason.nvim, mason-lspconfig.nvim, nvim-lspconfig
        ├── tools/                  # (empty — drop tool plugin specs here)
        └── ui/
            └── colorscheme.lua     # gruvbox.nvim (dark hard + transparent background)
```

---

## Keybindings

**Leader key:** `Space`

### General & Windows

| Key | Mode | Action |
| --- | --- | --- |
| `Ctrl+s` | Normal, Insert | Save current file |
| `Ctrl+h` | Normal | Focus left window |
| `Ctrl+j` | Normal | Focus lower window |
| `Ctrl+k` | Normal | Focus upper window |
| `Ctrl+l` | Normal | Focus right window |
| `Ctrl+p` / `<Space>f` | Normal | Open fuzzy file finder |
| `Ctrl+t` / `<Space>s` | Normal | Search functions & variables across workspace (LSP) |
| `<Space>d` | Normal | Search functions & variables in current file (LSP) |

### Fuzzy Finder (Files & LSP Symbols)

- **Files:** `Ctrl+p`, `<Space>f`, or `:FindFiles` (respects `.gitignore` inside Git repos)
- **Workspace symbols (all files):** `Ctrl+t`, `<Space>s`, or `:FindSymbols` (searches functions, variables, structs, classes across every file via LSP)
- **Current file symbols:** `<Space>d` or `:FindDocSymbols`

| Key | Mode | Action |
| --- | --- | --- |
| `Down` / `Ctrl+n` / `Ctrl+j` | Insert, Normal | Next match (`j` in Normal) |
| `Up` / `Ctrl+p` / `Ctrl+k` | Insert, Normal | Previous match (`k` in Normal) |
| `Enter` | Insert, Normal | Open selected file / jump to symbol |
| `Ctrl+v` | Insert, Normal | Open in vertical split |
| `Ctrl+s` | Insert, Normal | Open in horizontal split |
| `Esc` / `Ctrl+c` | Insert, Normal | Close fuzzy finder (`q` in Normal) |

### Top Workspace Tabs

The top bar shows your workspace folder badge on the left and all open file buffers as tabs (`●` = modified, click tab name to switch, click `×` to close).

| Key | Mode | Action |
| --- | --- | --- |
| `Tab` | Normal | Next tab |
| `Shift+Tab` | Normal | Previous tab |
| `Ctrl+w` | Normal, Insert, Visual | Close 1 current tab (default Vim `Ctrl+w` disabled; keeps window & Miller layout intact) |
| `<Space>x` | Normal | Close current tab (alternative) |

### Right-Side Miller Columns (`Parent | Current`)

Toggle on/off with `:e` (no arguments) or `:E`. Standard Vim motions (`j`, `k`, `gg`, `G`, `/`, `?`, `n`, `N`) work natively inside the columns.

| Key | Column | Action |
| --- | --- | --- |
| `h` / `-` / `Left` | Current | Go up to parent directory |
| `l` / `Enter` / `Right` | Current | Enter directory, or open file in left editor pane |
| `o` | Current | Open file in editor while keeping cursor in Miller |
| `.` | Current | Toggle hidden dotfiles |
| `a` | Current | Create file (end name with `/` to create a folder) |
| `r` | Current | Rename file or directory |
| `d` | Current | Delete file or directory (asks confirmation) |
| `R` | Current | Refresh directory listing |
| `q` | Parent / Current | Close Miller columns |
| `l` / `Enter` | Parent | Jump into selected sibling directory or open file |
| `h` | Parent | Go up a directory |

### Code Completion (`blink.cmp`)

Completion **never auto-opens while typing** — press `Ctrl+Space` when you want suggestions (pulls from LSP, file paths, snippets, and open buffers).

| Key | Mode | Action |
| --- | --- | --- |
| `Ctrl+Space` | Insert | Show suggestions / toggle documentation |
| `Enter` / `Ctrl+y` | Insert | Accept selected suggestion |
| `Down` / `Ctrl+n` | Insert | Next suggestion |
| `Up` / `Ctrl+p` | Insert | Previous suggestion |
| `Ctrl+e` | Insert | Close suggestion menu |
| `Ctrl+b` / `Ctrl+f` | Insert | Scroll documentation up / down |

### LSP (active when a language server is attached)

| Key | Mode | Action |
| --- | --- | --- |
| `gd` | Normal | Go to definition |
| `gD` | Normal | Go to declaration |
| `gr` | Normal | List references |
| `gi` | Normal | Go to implementation |
| `K` | Normal | Hover documentation |
| `<Space>rn` | Normal | Rename symbol |
| `<Space>ca` | Normal | Code actions |

---

## Commands

| Command | Action |
| --- | --- |
| `:e` (no args) / `:E` | Toggle right-side Miller columns on/off (`:e <file>`, `:e!`, and `:edit` still work normally) |
| `:MillerToggle` | Toggle right-side Miller columns |
| `:MillerOpen [dir]` | Open Miller columns at current file's directory or `[dir]` |
| `:MillerClose` | Close Miller columns |
| `:FindFiles [dir]` | Open fuzzy file finder in current workspace or `[dir]` |
| `:FindSymbols` | Fuzzy search functions/variables across every file in workspace (LSP) |
| `:FindDocSymbols` | Fuzzy search functions/variables in current file (LSP) |
| `:Mason` | Open Mason UI to install/manage LSP servers |
| `:Lazy` | Open `lazy.nvim` plugin manager UI |
| `:TSUpdate` | Update Tree-sitter parsers |

---

## Languages & Plugins

### Tree-sitter Parsers Configured
`lua`, `vim`, `vimdoc`, `markdown`, `markdown_inline`, `c`, `cpp`, `c_sharp`, `python`, `rust`, `go`, `java`, `json`, `yaml` (configured in `lua/plugins/editor/treesitter.lua`).

### Language Servers (LSP)
- **Installed & auto-enabled:** `lua_ls` (Lua), `clangd` (C / C++ with `--background-index`), `rust_analyzer` (Rust with Cargo + Clippy)
- **Install more via `:Mason`** (or uncomment in `lua/plugins/lsp/lsp.lua`):
  - Ready now: `jdtls` (Java), `omnisharp` (C#)
  - Requires toolchain: `pyright`, `json-lsp`, `yaml-language-server` (`npm`); `gopls` (`go`)

### Adding New Plugins
Drop a `.lua` file returning a `lazy.nvim` plugin spec into any folder or subfolder under `lua/plugins/` (e.g., `lua/plugins/tools/telescope.lua`). `lua/config/lazy.lua` automatically discovers and loads it on startup.
