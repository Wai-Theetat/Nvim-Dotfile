-- Bootstrap lazy.nvim
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.uv.fs_stat(lazypath) then
  local out = vim.fn.system({
    "git",
    "clone",
    "--filter=blob:none",
    "https://github.com/folke/lazy.nvim.git",
    "--branch=stable",
    lazypath,
  })
  if vim.v.shell_error ~= 0 then
    vim.api.nvim_echo({
      { "Failed to clone lazy.nvim:\n", "ErrorMsg" },
      { out, "WarningMsg" },
    }, true, {})
  end
end
vim.opt.rtp:prepend(lazypath)

-- Automatically discover lua/plugins/ and any nested sub-folders containing .lua specs.
-- Empty category folders are skipped so lazy.nvim won't error before you add plugins.
local function collect_plugin_imports(root_dir, base_module)
  local imports = {}

  local function scan(dir, mod_prefix)
    local handle = vim.uv.fs_scandir(dir)
    if not handle then
      return
    end

    local has_lua_files = false
    local subdirs = {}

    while true do
      local name, ftype = vim.uv.fs_scandir_next(handle)
      if not name then
        break
      end
      if not name:match("^%.") then
        if ftype == "link" then
          local stat = vim.uv.fs_stat(dir .. "/" .. name)
          ftype = stat and stat.type or ftype
        end
        if ftype == "file" and name:sub(-4) == ".lua" then
          has_lua_files = true
        elseif ftype == "directory" then
          table.insert(subdirs, name)
        end
      end
    end

    if has_lua_files then
      table.insert(imports, { import = mod_prefix })
    end

    table.sort(subdirs)
    for _, subdir in ipairs(subdirs) do
      scan(dir .. "/" .. subdir, mod_prefix .. "." .. subdir)
    end
  end

  scan(root_dir, base_module)
  return imports
end

local plugins_dir = vim.fn.stdpath("config") .. "/lua/plugins"

require("lazy").setup({
  spec = collect_plugin_imports(plugins_dir, "plugins"),
  performance = {
    rtp = {
      paths = { "/usr/lib/nvim" },
    },
  },
})
