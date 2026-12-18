-- VSCode-style top workspace & buffer tab bar (pure Lua, zero external plugins)
-- Keymaps: <Tab> / <S-Tab> switch tabs, <C-w> / <leader>x close current tab, mouse click to switch/close

local M = {}

local api = vim.api

local function set_highlights()
  -- Gruvbox Dark Hard palette matching Alacritty
  api.nvim_set_hl(0, "TabLineFill", { bg = "NONE" })
  api.nvim_set_hl(0, "TabLineWorkspace", { fg = "#1d2021", bg = "#d79921", bold = true })
  api.nvim_set_hl(0, "TabLineSel", { fg = "#fbf1c7", bg = "#504945", bold = true })
  api.nvim_set_hl(0, "TabLineSelMod", { fg = "#fabd2f", bg = "#504945", bold = true })
  api.nvim_set_hl(0, "TabLine", { fg = "#a89984", bg = "#1d2021" })
  api.nvim_set_hl(0, "TabLineMod", { fg = "#fabd2f", bg = "#1d2021" })
  api.nvim_set_hl(0, "TabLineSep", { fg = "#3c3836", bg = "NONE" })
end

local function is_editor_win(win)
  if not (win and api.nvim_win_is_valid(win)) then
    return false
  end
  if api.nvim_win_get_config(win).relative ~= "" then
    return false
  end
  local buf = api.nvim_win_get_buf(win)
  return vim.bo[buf].filetype ~= "miller" and vim.bo[buf].buftype == ""
end

local function get_editor_win()
  local cur = api.nvim_get_current_win()
  if is_editor_win(cur) then
    return cur
  end
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if is_editor_win(win) then
      return win
    end
  end
  return cur
end

local function get_listed_buffers()
  local bufs = {}
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted and vim.bo[buf].buftype == "" then
      table.insert(bufs, buf)
    end
  end
  return bufs
end

local function switch_to_buf(buf)
  if not (buf and api.nvim_buf_is_valid(buf)) then
    return
  end
  local win = get_editor_win()
  if win and api.nvim_win_is_valid(win) then
    api.nvim_set_current_win(win)
    api.nvim_win_set_buf(win, buf)
  end
end

function M.cycle(step)
  local bufs = get_listed_buffers()
  if #bufs <= 1 then
    return
  end
  local win = get_editor_win()
  local cur = api.nvim_win_get_buf(win)
  local idx = 1
  for i, b in ipairs(bufs) do
    if b == cur then
      idx = i
      break
    end
  end
  local next_idx = ((idx - 1 + step) % #bufs) + 1
  switch_to_buf(bufs[next_idx])
end

function M.close_buf(target_buf)
  local win = get_editor_win()
  local buf = target_buf or api.nvim_win_get_buf(win)
  if not (buf and api.nvim_buf_is_valid(buf)) then
    return
  end

  if vim.bo[buf].modified then
    local name = vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ":t")
    if name == "" then
      name = "[No Name]"
    end
    local choice = vim.fn.confirm("Save changes to " .. name .. "?", "&Yes\n&No\n&Cancel", 3)
    if choice == 1 then
      api.nvim_buf_call(buf, function()
        vim.cmd.write()
      end)
    elseif choice ~= 2 then
      return
    end
  end

  local bufs = get_listed_buffers()
  local replacement = nil
  for i, b in ipairs(bufs) do
    if b == buf then
      replacement = bufs[i + 1] or bufs[i - 1]
      break
    end
  end

  -- Keep editor window layout intact (don't collapse splits / Miller columns)
  if not replacement then
    replacement = api.nvim_create_buf(true, false)
  end

  for _, w in ipairs(api.nvim_list_wins()) do
    if api.nvim_win_is_valid(w) and api.nvim_win_get_buf(w) == buf then
      api.nvim_win_set_buf(w, replacement)
    end
  end

  pcall(api.nvim_buf_delete, buf, { force = true })
end

-- Click callbacks exposed via Vimscript expression for Neovim tabline `%@...@`
_G.UserTablineSwitch = function(buf, _, _, _)
  switch_to_buf(buf)
end

_G.UserTablineClose = function(buf, _, _, _)
  M.close_buf(buf)
end

function M.render()
  local parts = {}

  -- Workspace badge on the far left (current working directory name)
  local ws = vim.fn.fnamemodify(vim.uv.cwd() or "", ":t")
  if ws == "" then
    ws = "/"
  end
  table.insert(parts, "%#TabLineWorkspace# " .. ws:gsub("%%", "%%%%") .. " %#TabLineSep# ")

  local bufs = get_listed_buffers()
  local editor_win = get_editor_win()
  local active_buf = (editor_win and api.nvim_win_is_valid(editor_win)) and api.nvim_win_get_buf(editor_win) or -1

  -- Detect duplicate basenames so we show parent/file like VSCode
  local counts = {}
  local names = {}
  for _, buf in ipairs(bufs) do
    local full = api.nvim_buf_get_name(buf)
    local base = full ~= "" and vim.fn.fnamemodify(full, ":t") or "[No Name]"
    names[buf] = { full = full, base = base }
    counts[base] = (counts[base] or 0) + 1
  end

  for _, buf in ipairs(bufs) do
    local info = names[buf]
    local label = info.base
    if counts[label] > 1 and info.full ~= "" then
      local parent = vim.fn.fnamemodify(info.full, ":h:t")
      if parent ~= "" then
        label = parent .. "/" .. label
      end
    end
    label = label:gsub("%%", "%%%%")

    local is_active = (buf == active_buf)
    local is_mod = vim.bo[buf].modified
    local hl = is_active and "%#TabLineSel#" or "%#TabLine#"
    local mod_hl = is_active and "%#TabLineSelMod#" or "%#TabLineMod#"

    local mod_str = is_mod and (mod_hl .. " ●" .. hl) or ""
    local tab_label = string.format("%%%d@v:lua.UserTablineSwitch@%s %s%s %%X", buf, hl, label, mod_str)
    local close_btn = string.format("%%%d@v:lua.UserTablineClose@%s× %%X", buf, hl)

    table.insert(parts, tab_label .. close_btn .. "%#TabLineSep# ")
  end

  table.insert(parts, "%#TabLineFill#%T")
  return table.concat(parts)
end

function M.setup()
  set_highlights()

  api.nvim_create_autocmd("ColorScheme", {
    group = api.nvim_create_augroup("UserTabline", { clear = true }),
    callback = set_highlights,
  })

  vim.o.showtabline = 2
  vim.o.tabline = "%!v:lua.require('config.tabline').render()"

  vim.keymap.set("n", "<Tab>", function()
    M.cycle(1)
  end, { silent = true, desc = "Next workspace tab" })

  vim.keymap.set("n", "<S-Tab>", function()
    M.cycle(-1)
  end, { silent = true, desc = "Previous workspace tab" })

  -- Disable Neovim default <C-w> mappings (window prefix, <C-w>d diagnostics, insert delete-word)
  pcall(vim.keymap.del, "n", "<C-w>d")
  pcall(vim.keymap.del, "n", "<C-w><C-d>")
  pcall(vim.keymap.del, "i", "<C-w>")

  vim.keymap.set("n", "<C-w>", function()
    M.close_buf()
  end, { silent = true, nowait = true, desc = "Close current workspace tab" })

  vim.keymap.set("i", "<C-w>", function()
    vim.cmd("stopinsert")
    M.close_buf()
  end, { silent = true, nowait = true, desc = "Close current workspace tab" })

  vim.keymap.set("x", "<C-w>", function()
    api.nvim_feedkeys(api.nvim_replace_termcodes("<Esc>", true, false, true), "nx", false)
    M.close_buf()
  end, { silent = true, nowait = true, desc = "Close current workspace tab" })

  vim.keymap.set("n", "<leader>x", function()
    M.close_buf()
  end, { silent = true, desc = "Close current workspace tab" })
end

return M
