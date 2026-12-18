-- Docked right-side Miller columns file explorer (Parent | Current, pure Lua, zero external plugins)
-- Toggle on/off with :e (no args) or :E (also :MillerToggle / :MillerOpen / :MillerClose)

local M = {}

local uv = vim.uv
local api = vim.api
local ns = api.nvim_create_namespace("UserMillerColumns")
local augroup = api.nvim_create_augroup("UserMillerColumns", { clear = true })

local state = {
  is_open = false,
  show_hidden = false,
  current_dir = nil,
  target_win = nil,
  wins = { parent = nil, current = nil },
  bufs = { parent = nil, current = nil },
  entries = { parent = {}, current = {} },
  -- Remember cursor filename per directory as you navigate up/down
  history = {},
}

local function norm(path)
  local p = vim.fs.normalize(path)
  if p ~= "/" and p:sub(-1) == "/" then
    p = p:sub(1, -2)
  end
  return p
end

local function parent_dir(dir)
  local p = norm(dir)
  if p == "/" then
    return nil
  end
  local up = vim.fs.dirname(p)
  if not up or up == p then
    return nil
  end
  return norm(up)
end

local function is_valid_win(win)
  return win and api.nvim_win_is_valid(win)
end

local function is_valid_buf(buf)
  return buf and api.nvim_buf_is_valid(buf)
end

local function is_miller_win(win)
  return win == state.wins.parent or win == state.wins.current
end

local function read_dir(dir)
  local entries = {}
  local handle = uv.fs_scandir(dir)
  if not handle then
    return entries
  end

  while true do
    local name, ftype = uv.fs_scandir_next(handle)
    if not name then
      break
    end
    if state.show_hidden or name:sub(1, 1) ~= "." then
      local full = (dir == "/" and "/" or (dir .. "/")) .. name
      local is_link = (ftype == "link")
      local is_dir = (ftype == "directory")
      if is_link or not ftype then
        local st = uv.fs_stat(full)
        is_dir = st ~= nil and st.type == "directory"
      end
      table.insert(entries, {
        name = name,
        path = full,
        is_dir = is_dir,
        is_link = is_link,
      })
    end
  end

  table.sort(entries, function(a, b)
    if a.is_dir ~= b.is_dir then
      return a.is_dir
    end
    return a.name:lower() < b.name:lower()
  end)

  return entries
end

local function create_scratch_buf(name)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].modifiable = false
  vim.bo[buf].filetype = "miller"
  pcall(api.nvim_buf_set_name, buf, name)
  return buf
end

local function configure_pane_win(win, cursorline)
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].foldcolumn = "0"
  vim.wo[win].wrap = false
  vim.wo[win].cursorline = cursorline
  vim.wo[win].spell = false
  vim.wo[win].list = false
  vim.wo[win].statuscolumn = ""
end

local function set_winbar(win, title, hl)
  if not is_valid_win(win) then
    return
  end
  local safe = title:gsub("%%", "%%%%")
  vim.wo[win].winbar = string.format("%%#%s# %s %%*", hl or "Title", safe)
end

local function render_dir_buf(buf, entries, highlight_name)
  if not is_valid_buf(buf) then
    return nil
  end

  vim.bo[buf].modifiable = true
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)

  local lines = {}
  local target_row = 1

  if #entries == 0 then
    lines = { " (empty)" }
  else
    for i, item in ipairs(entries) do
      local suffix = item.is_dir and "/" or (item.is_link and "@" or "")
      lines[i] = " " .. item.name .. suffix
      if highlight_name and item.name == highlight_name then
        target_row = i
      end
    end
  end

  api.nvim_buf_set_lines(buf, 0, -1, false, lines)

  if #entries == 0 then
    api.nvim_buf_set_extmark(buf, ns, 0, 0, {
      end_row = 0,
      end_col = #lines[1],
      hl_group = "Comment",
    })
  else
    for i, item in ipairs(entries) do
      local row = i - 1
      if item.is_dir then
        api.nvim_buf_set_extmark(buf, ns, row, 0, {
          end_row = row,
          end_col = #lines[i],
          hl_group = "Directory",
        })
      elseif item.is_link then
        api.nvim_buf_set_extmark(buf, ns, row, 0, {
          end_row = row,
          end_col = #lines[i],
          hl_group = "Special",
        })
      end
      if highlight_name and item.name == highlight_name then
        api.nvim_buf_set_extmark(buf, ns, row, 0, {
          line_hl_group = "Visual",
        })
      end
    end
  end

  vim.bo[buf].modifiable = false
  return target_row
end

local function current_entry()
  if not is_valid_win(state.wins.current) then
    return nil
  end
  local row = api.nvim_win_get_cursor(state.wins.current)[1]
  return state.entries.current[row]
end

local function record_cursor_history()
  local item = current_entry()
  if item and state.current_dir then
    state.history[state.current_dir] = item.name
  end
end

local function render_all(select_name)
  if not state.is_open then
    return
  end

  -- 1. Parent column
  local pdir = parent_dir(state.current_dir)
  local current_basename = vim.fs.basename(state.current_dir)
  if pdir then
    state.entries.parent = read_dir(pdir)
    local prow = render_dir_buf(state.bufs.parent, state.entries.parent, current_basename)
    set_winbar(state.wins.parent, vim.fs.basename(pdir) == "" and "/" or vim.fs.basename(pdir), "Comment")
    if prow and is_valid_win(state.wins.parent) then
      pcall(api.nvim_win_set_cursor, state.wins.parent, { prow, 0 })
    end
  else
    state.entries.parent = {}
    render_dir_buf(state.bufs.parent, {}, nil)
    set_winbar(state.wins.parent, "/", "Comment")
  end

  -- 2. Current column
  state.entries.current = read_dir(state.current_dir)
  local target_name = select_name or state.history[state.current_dir]
  local crow = render_dir_buf(state.bufs.current, state.entries.current, nil)
  if target_name then
    for i, item in ipairs(state.entries.current) do
      if item.name == target_name then
        crow = i
        break
      end
    end
  end

  local short_dir = vim.fn.fnamemodify(state.current_dir, ":~")
  set_winbar(state.wins.current, short_dir, "Title")

  if crow and is_valid_win(state.wins.current) then
    local max_row = math.max(1, api.nvim_buf_line_count(state.bufs.current))
    pcall(api.nvim_win_set_cursor, state.wins.current, { math.min(crow, max_row), 0 })
  end

  record_cursor_history()
end

local function find_editor_win()
  if is_valid_win(state.target_win) and not is_miller_win(state.target_win) then
    return state.target_win
  end
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if not is_miller_win(win) and api.nvim_win_get_config(win).relative == "" then
      state.target_win = win
      return win
    end
  end
  return nil
end

local function open_file_in_editor(path, focus_editor)
  local win = find_editor_win()
  if not win then
    vim.cmd("topleft vsplit")
    win = api.nvim_get_current_win()
    state.target_win = win
  end

  api.nvim_set_current_win(win)
  vim.cmd.edit(vim.fn.fnameescape(path))

  if not focus_editor and is_valid_win(state.wins.current) then
    api.nvim_set_current_win(state.wins.current)
  end
end

local function go_parent()
  local pdir = parent_dir(state.current_dir)
  if not pdir then
    return
  end
  local old_name = vim.fs.basename(state.current_dir)
  state.current_dir = pdir
  render_all(old_name)
end

local function enter_item(focus_editor)
  local item = current_entry()
  if not item then
    return
  end
  if item.is_dir then
    state.history[state.current_dir] = item.name
    state.current_dir = norm(item.path)
    render_all()
  else
    open_file_in_editor(item.path, focus_editor)
  end
end

local function create_entry()
  vim.ui.input({ prompt = "Create (end with / for dir): " }, function(input)
    if not input or input == "" then
      return
    end
    local is_dir = input:sub(-1) == "/"
    local clean = is_dir and input:sub(1, -2) or input
    local target = norm(state.current_dir .. "/" .. clean)
    if is_dir then
      vim.fn.mkdir(target, "p")
    else
      vim.fn.mkdir(vim.fs.dirname(target), "p")
      local fd = uv.fs_open(target, "a", 420)
      if fd then
        uv.fs_close(fd)
      end
    end
    render_all(vim.fs.basename(target))
  end)
end

local function rename_entry()
  local item = current_entry()
  if not item then
    return
  end
  vim.ui.input({ prompt = "Rename to: ", default = item.name }, function(input)
    if not input or input == "" or input == item.name then
      return
    end
    local dest = norm(state.current_dir .. "/" .. input)
    local ok, err = uv.fs_rename(item.path, dest)
    if not ok then
      vim.notify("Rename failed: " .. tostring(err), vim.log.levels.ERROR)
      return
    end
    render_all(vim.fs.basename(dest))
  end)
end

local function delete_entry()
  local item = current_entry()
  if not item then
    return
  end
  local choice = vim.fn.confirm("Delete " .. item.name .. "?", "&Yes\n&No", 2)
  if choice ~= 1 then
    return
  end
  local ok = vim.fn.delete(item.path, item.is_dir and "rf" or "") == 0
  if not ok then
    vim.notify("Delete failed: " .. item.path, vim.log.levels.ERROR)
    return
  end
  render_all()
end

local function set_keymaps()
  local function map(buf, lhs, rhs, desc)
    vim.keymap.set("n", lhs, rhs, { buffer = buf, silent = true, nowait = true, desc = "Miller: " .. desc })
  end

  -- Current column: full Vim navigation (j/k/gg/G/search) + h/l Miller movement
  local cbuf = state.bufs.current
  map(cbuf, "h", go_parent, "Go to parent directory")
  map(cbuf, "<Left>", go_parent, "Go to parent directory")
  map(cbuf, "-", go_parent, "Go to parent directory")
  map(cbuf, "l", function() enter_item(true) end, "Enter dir / open file")
  map(cbuf, "<Right>", function() enter_item(true) end, "Enter dir / open file")
  map(cbuf, "<CR>", function() enter_item(true) end, "Enter dir / open file")
  map(cbuf, "o", function() enter_item(false) end, "Open file (keep focus in Miller)")
  map(cbuf, ".", function()
    state.show_hidden = not state.show_hidden
    render_all()
  end, "Toggle hidden files")
  map(cbuf, "a", create_entry, "Create file/directory")
  map(cbuf, "r", rename_entry, "Rename item")
  map(cbuf, "d", delete_entry, "Delete item")
  map(cbuf, "R", function() render_all() end, "Refresh")
  map(cbuf, "q", function() M.close() end, "Close Miller columns")

  -- Parent column: allow navigating with Vim keys & jumping into any sibling dir
  local pbuf = state.bufs.parent
  local function jump_from_parent()
    if not is_valid_win(state.wins.parent) then
      return
    end
    local row = api.nvim_win_get_cursor(state.wins.parent)[1]
    local item = state.entries.parent[row]
    if not item then
      return
    end
    if item.is_dir then
      state.current_dir = norm(item.path)
      render_all()
      if is_valid_win(state.wins.current) then
        api.nvim_set_current_win(state.wins.current)
      end
    else
      open_file_in_editor(item.path, true)
    end
  end
  map(pbuf, "l", jump_from_parent, "Enter selected parent item")
  map(pbuf, "<CR>", jump_from_parent, "Enter selected parent item")
  map(pbuf, "h", function()
    go_parent()
    if is_valid_win(state.wins.current) then
      api.nvim_set_current_win(state.wins.current)
    end
  end, "Go up a directory")
  map(pbuf, "q", function() M.close() end, "Close Miller columns")
end

local function compute_widths()
  local total = vim.o.columns
  local panel = math.floor(total * 0.36)
  panel = math.max(26, math.min(panel, 48))
  local content = panel - 1 -- account for 1 vertical separator between Parent and Current
  local w_parent = math.max(10, math.floor(content * 0.42))
  local w_current = math.max(14, content - w_parent)
  return panel, w_parent, w_current
end

function M.close()
  if not state.is_open then
    return
  end
  state.is_open = false
  api.nvim_clear_autocmds({ group = augroup })

  local editor_win = find_editor_win()
  for _, key in ipairs({ "current", "parent" }) do
    local win = state.wins[key]
    if is_valid_win(win) then
      pcall(api.nvim_win_close, win, true)
    end
    state.wins[key] = nil
    state.bufs[key] = nil
  end

  if is_valid_win(editor_win) then
    pcall(api.nvim_set_current_win, editor_win)
  end
end

function M.open(dir)
  if state.is_open then
    if is_valid_win(state.wins.current) then
      api.nvim_set_current_win(state.wins.current)
    end
    return
  end

  state.target_win = api.nvim_get_current_win()

  local initial_file = nil
  if dir and dir ~= "" then
    state.current_dir = norm(vim.fn.fnamemodify(dir, ":p"))
  else
    local bufname = api.nvim_buf_get_name(0)
    if bufname ~= "" and uv.fs_stat(bufname) then
      state.current_dir = norm(vim.fs.dirname(bufname))
      initial_file = vim.fs.basename(bufname)
    else
      state.current_dir = norm(uv.cwd())
    end
  end

  state.bufs.parent = create_scratch_buf("miller://parent")
  state.bufs.current = create_scratch_buf("miller://current")

  local panel_width, w_parent, w_current = compute_widths()
  local saved_ea = vim.o.equalalways
  vim.o.equalalways = false

  -- Dock 2 vertical columns (Parent | Current) on the far right edge
  vim.cmd("botright " .. panel_width .. "vsplit")
  state.wins.parent = api.nvim_get_current_win()
  api.nvim_win_set_buf(state.wins.parent, state.bufs.parent)
  configure_pane_win(state.wins.parent, true)

  vim.cmd("rightbelow " .. w_current .. "vsplit")
  state.wins.current = api.nvim_get_current_win()
  api.nvim_win_set_buf(state.wins.current, state.bufs.current)
  configure_pane_win(state.wins.current, true)

  api.nvim_win_set_width(state.wins.parent, w_parent)
  api.nvim_win_set_width(state.wins.current, w_current)
  vim.wo[state.wins.parent].winfixwidth = true
  vim.wo[state.wins.current].winfixwidth = true
  vim.o.equalalways = saved_ea

  state.is_open = true
  set_keymaps()

  api.nvim_create_autocmd("CursorMoved", {
    group = augroup,
    buffer = state.bufs.current,
    callback = record_cursor_history,
  })

  -- If either Miller window is closed manually (e.g. :q), close the whole Miller dock cleanly
  api.nvim_create_autocmd("WinClosed", {
    group = augroup,
    callback = function(ev)
      local closed = tonumber(ev.match)
      if state.is_open and is_miller_win(closed) then
        vim.schedule(function()
          M.close()
        end)
      end
    end,
  })

  -- Auto-close Miller columns if it's the only thing left when quitting the editor
  api.nvim_create_autocmd("WinEnter", {
    group = augroup,
    callback = function()
      if not state.is_open then
        return
      end
      local non_miller = 0
      for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
        if not is_miller_win(win) and api.nvim_win_get_config(win).relative == "" then
          non_miller = non_miller + 1
        end
      end
      if non_miller == 0 then
        state.is_open = false
        api.nvim_clear_autocmds({ group = augroup })
        if is_valid_win(state.wins.parent) then
          pcall(api.nvim_win_close, state.wins.parent, true)
        end
        pcall(vim.cmd, "quit")
      end
    end,
  })

  api.nvim_set_current_win(state.wins.current)
  render_all(initial_file)
end

function M.toggle()
  if state.is_open then
    M.close()
  else
    M.open()
  end
end

function M.setup()
  api.nvim_create_user_command("E", function()
    M.toggle()
  end, { desc = "Toggle right-side Miller columns" })

  api.nvim_create_user_command("MillerToggle", function()
    M.toggle()
  end, { desc = "Toggle right-side Miller columns" })

  api.nvim_create_user_command("MillerOpen", function(opts)
    M.open(opts.args)
  end, { nargs = "?", complete = "dir", desc = "Open right-side Miller columns" })

  api.nvim_create_user_command("MillerClose", function()
    M.close()
  end, { desc = "Close right-side Miller columns" })

  -- Allow bare `:e<CR>` to toggle Miller columns without breaking `:e <file>`, `:e!`, or `:edit`
  vim.keymap.set("c", "<CR>", function()
    if vim.fn.getcmdtype() == ":" and vim.fn.getcmdline() == "e" then
      return "<C-u>E<CR>"
    end
    return "<CR>"
  end, { expr = true, desc = "Toggle Miller columns on bare :e" })
end

return M
