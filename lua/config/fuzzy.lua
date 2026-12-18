-- Pure-Lua fuzzy finder: Files + LSP Workspace/Document Symbols (zero external plugins)
-- Files:             <C-p>, <leader>f, :FindFiles
-- Workspace Symbols: <C-t>, <leader>s, :FindSymbols
-- Document Symbols:  <leader>d, :FindDocSymbols

local M = {}

local api = vim.api
local uv = vim.uv
local ns = api.nvim_create_namespace("UserFuzzyFinder")
local augroup = api.nvim_create_augroup("UserFuzzyFinder", { clear = true })

local IGNORED_DIRS = {
  [".git"] = true,
  ["node_modules"] = true,
  ["target"] = true,
  [".venv"] = true,
  ["venv"] = true,
  ["__pycache__"] = true,
  ["build"] = true,
  ["dist"] = true,
  [".cache"] = true,
  [".next"] = true,
  [".gradle"] = true,
  ["obj"] = true,
  ["bin"] = true,
}

local SYMBOL_KINDS = {
  [1] = { tag = "File", hl = "FuzzyDir" },
  [2] = { tag = "Mod", hl = "Include" },
  [3] = { tag = "Ns", hl = "Include" },
  [4] = { tag = "Pkg", hl = "Include" },
  [5] = { tag = "Class", hl = "Type" },
  [6] = { tag = "Method", hl = "Function" },
  [7] = { tag = "Prop", hl = "Identifier" },
  [8] = { tag = "Field", hl = "Identifier" },
  [9] = { tag = "Ctor", hl = "Function" },
  [10] = { tag = "Enum", hl = "Type" },
  [11] = { tag = "Iface", hl = "Type" },
  [12] = { tag = "Fn", hl = "Function" },
  [13] = { tag = "Var", hl = "Identifier" },
  [14] = { tag = "Const", hl = "Constant" },
  [15] = { tag = "Str", hl = "String" },
  [16] = { tag = "Num", hl = "Number" },
  [17] = { tag = "Bool", hl = "Boolean" },
  [18] = { tag = "Arr", hl = "Type" },
  [19] = { tag = "Obj", hl = "Type" },
  [20] = { tag = "Key", hl = "Identifier" },
  [21] = { tag = "Null", hl = "Constant" },
  [22] = { tag = "EnumM", hl = "Constant" },
  [23] = { tag = "Struct", hl = "Type" },
  [24] = { tag = "Event", hl = "Special" },
  [25] = { tag = "Op", hl = "Operator" },
  [26] = { tag = "TParam", hl = "Type" },
}

local MAX_FILES = 20000
local MAX_RESULTS = 100

local state = {
  is_open = false,
  mode = "files", -- "files" | "workspace_symbols" | "document_symbols"
  root = nil,
  target_win = nil,
  source_buf = nil,
  prompt_buf = nil,
  prompt_win = nil,
  list_buf = nil,
  list_win = nil,
  all_files = {},
  all_symbols = {},
  results = {}, -- for files: string[]; for symbols: table[]
  positions = {}, -- matched char positions
  selected = 1,
  last_query = nil,
  req_id = 0,
  debounce_timer = nil,
}

local function set_highlights()
  api.nvim_set_hl(0, "FuzzyMatch", { fg = "#fabd2f", bold = true })
  api.nvim_set_hl(0, "FuzzySelection", { fg = "#fbf1c7", bg = "#504945", bold = true })
  api.nvim_set_hl(0, "FuzzyPromptPrefix", { fg = "#b8bb26", bold = true })
  api.nvim_set_hl(0, "FuzzyDir", { fg = "#a89984" })
end

local function is_valid_win(win)
  return win and api.nvim_win_is_valid(win)
end

local function is_valid_buf(buf)
  return buf and api.nvim_buf_is_valid(buf)
end

local function is_editor_win(win)
  if not is_valid_win(win) then
    return false
  end
  if api.nvim_win_get_config(win).relative ~= "" then
    return false
  end
  local buf = api.nvim_win_get_buf(win)
  return vim.bo[buf].filetype ~= "miller" and vim.bo[buf].buftype == ""
end

local function find_editor_win()
  if is_editor_win(state.target_win) then
    return state.target_win
  end
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if is_editor_win(win) then
      return win
    end
  end
  return nil
end

local function rel_path(abs_path, root)
  local norm = vim.fs.normalize(abs_path)
  if root and vim.startswith(norm, root .. "/") then
    return norm:sub(#root + 2)
  end
  return vim.fn.fnamemodify(norm, ":~:.")
end

local function collect_files_git(root)
  local check = vim.fn.systemlist({ "git", "-C", root, "rev-parse", "--is-inside-work-tree" })
  if vim.v.shell_error ~= 0 or check[1] ~= "true" then
    return nil
  end

  local out = vim.fn.systemlist({
    "git",
    "-C",
    root,
    "ls-files",
    "--cached",
    "--others",
    "--exclude-standard",
  })
  if vim.v.shell_error ~= 0 then
    return nil
  end

  local files = {}
  for _, rel in ipairs(out) do
    if rel ~= "" then
      table.insert(files, rel)
      if #files >= MAX_FILES then
        break
      end
    end
  end
  table.sort(files)
  return files
end

local function collect_files_fs(root)
  local files = {}

  local function scan(abs_dir, rel_prefix)
    if #files >= MAX_FILES then
      return
    end
    local handle = uv.fs_scandir(abs_dir)
    if not handle then
      return
    end

    local subdirs = {}
    while true do
      local name, ftype = uv.fs_scandir_next(handle)
      if not name then
        break
      end
      local abs_path = abs_dir .. "/" .. name
      if ftype == "link" or not ftype then
        local st = uv.fs_stat(abs_path)
        ftype = st and st.type or nil
      end
      if ftype == "file" then
        local rel = rel_prefix == "" and name or (rel_prefix .. "/" .. name)
        table.insert(files, rel)
        if #files >= MAX_FILES then
          return
        end
      elseif ftype == "directory" and not IGNORED_DIRS[name] then
        table.insert(subdirs, { abs = abs_path, rel = rel_prefix == "" and name or (rel_prefix .. "/" .. name) })
      end
    end

    table.sort(subdirs, function(a, b)
      return a.rel < b.rel
    end)
    for _, sub in ipairs(subdirs) do
      scan(sub.abs, sub.rel)
      if #files >= MAX_FILES then
        return
      end
    end
  end

  scan(root, "")
  table.sort(files)
  return files
end

local function collect_files(root)
  return collect_files_git(root) or collect_files_fs(root)
end

local function update_title()
  if not is_valid_win(state.prompt_win) then
    return
  end
  local title
  if state.mode == "files" then
    title = string.format(" Find Files (%d/%d) ", #state.results, #state.all_files)
  elseif state.mode == "workspace_symbols" then
    title = string.format(" Workspace Symbols (%d) ", #state.results)
  else
    title = string.format(" Document Symbols (%d/%d) ", #state.results, #state.all_symbols)
  end
  pcall(api.nvim_win_set_config, state.prompt_win, {
    title = title,
    title_pos = "center",
  })
end

local function render_files_results()
  if #state.results == 0 then
    api.nvim_buf_set_lines(state.list_buf, 0, -1, false, { "  No matching files" })
    api.nvim_buf_set_extmark(state.list_buf, ns, 0, 0, {
      end_row = 0,
      end_col = 19,
      hl_group = "Comment",
    })
    return
  end

  local lines = {}
  for i, path in ipairs(state.results) do
    lines[i] = "  " .. path
  end
  api.nvim_buf_set_lines(state.list_buf, 0, -1, false, lines)

  for i, path in ipairs(state.results) do
    local row = i - 1
    local slash = path:match("^.*()/")
    if slash then
      api.nvim_buf_set_extmark(state.list_buf, ns, row, 2, {
        end_row = row,
        end_col = 2 + slash,
        hl_group = "FuzzyDir",
      })
    end

    if i == state.selected then
      api.nvim_buf_set_extmark(state.list_buf, ns, row, 0, {
        line_hl_group = "FuzzySelection",
        priority = 100,
      })
    end

    local pos_list = state.positions[i]
    if pos_list then
      for _, col in ipairs(pos_list) do
        api.nvim_buf_set_extmark(state.list_buf, ns, row, 2 + col, {
          end_row = row,
          end_col = 2 + col + 1,
          hl_group = "FuzzyMatch",
          priority = 200,
        })
      end
    end
  end
end

local function render_symbol_results()
  if #state.results == 0 then
    local msg = (state.mode == "workspace_symbols" and (state.last_query == nil or state.last_query == ""))
        and "  Type a function or variable name to search..."
      or "  No matching symbols"
    api.nvim_buf_set_lines(state.list_buf, 0, -1, false, { msg })
    api.nvim_buf_set_extmark(state.list_buf, ns, 0, 0, {
      end_row = 0,
      end_col = #msg,
      hl_group = "Comment",
    })
    return
  end

  local lines = {}
  local meta = {}
  for i, sym in ipairs(state.results) do
    local kind_info = SYMBOL_KINDS[sym.kind] or { tag = "Sym", hl = "Identifier" }
    local badge = string.format("[%s]", kind_info.tag)
    local padded_badge = string.format("%-8s", badge)
    local loc = sym.loc_label ~= "" and ("  " .. sym.loc_label) or ""
    lines[i] = "  " .. padded_badge .. " " .. sym.display .. loc
    meta[i] = {
      kind_hl = kind_info.hl,
      badge_start = 2,
      badge_end = 2 + #badge,
      name_start = 2 + #padded_badge + 1,
      loc_start = 2 + #padded_badge + 1 + #sym.display,
      loc_end = #lines[i],
    }
  end

  api.nvim_buf_set_lines(state.list_buf, 0, -1, false, lines)

  for i, m in ipairs(meta) do
    local row = i - 1
    api.nvim_buf_set_extmark(state.list_buf, ns, row, m.badge_start, {
      end_row = row,
      end_col = m.badge_end,
      hl_group = m.kind_hl,
    })

    if m.loc_end > m.loc_start then
      api.nvim_buf_set_extmark(state.list_buf, ns, row, m.loc_start, {
        end_row = row,
        end_col = m.loc_end,
        hl_group = "FuzzyDir",
      })
    end

    if i == state.selected then
      api.nvim_buf_set_extmark(state.list_buf, ns, row, 0, {
        line_hl_group = "FuzzySelection",
        priority = 100,
      })
    end

    local pos_list = state.positions[i]
    if pos_list then
      for _, col in ipairs(pos_list) do
        local c = m.name_start + col
        if c < m.loc_start then
          api.nvim_buf_set_extmark(state.list_buf, ns, row, c, {
            end_row = row,
            end_col = c + 1,
            hl_group = "FuzzyMatch",
            priority = 200,
          })
        end
      end
    end
  end
end

local function render_results()
  if not (is_valid_buf(state.list_buf) and is_valid_win(state.list_win)) then
    return
  end

  vim.bo[state.list_buf].modifiable = true
  api.nvim_buf_clear_namespace(state.list_buf, ns, 0, -1)

  if #state.results > 0 then
    state.selected = math.max(1, math.min(state.selected, #state.results))
  else
    state.selected = 1
  end

  if state.mode == "files" then
    render_files_results()
  else
    render_symbol_results()
  end

  vim.bo[state.list_buf].modifiable = false
  if #state.results > 0 then
    pcall(api.nvim_win_set_cursor, state.list_win, { state.selected, 0 })
  end
  update_title()
end

local function apply_symbol_filter(symbols, query)
  if query == "" then
    local limit = math.min(#symbols, MAX_RESULTS)
    state.results = vim.list_slice(symbols, 1, limit)
    state.positions = {}
  else
    local names = {}
    for i, sym in ipairs(symbols) do
      names[i] = sym.display
    end
    local matched = vim.fn.matchfuzzypos(names, query, { limit = MAX_RESULTS })
    local matched_names = matched[1] or {}
    local matched_pos = matched[2] or {}

    -- Map matched display strings back to symbol entries (preserving duplicates)
    local buckets = {}
    for _, sym in ipairs(symbols) do
      local key = sym.display
      buckets[key] = buckets[key] or {}
      table.insert(buckets[key], sym)
    end

    local out = {}
    local pos_out = {}
    local used = {}
    for i, name in ipairs(matched_names) do
      local bucket = buckets[name]
      if bucket then
        used[name] = (used[name] or 0) + 1
        local sym = bucket[used[name]]
        if sym then
          table.insert(out, sym)
          table.insert(pos_out, matched_pos[i])
        end
      end
    end
    state.results = out
    state.positions = pos_out
  end

  state.selected = 1
  render_results()
end

local function get_lsp_clients(method, buf)
  local clients = {}
  local seen = {}
  if buf and is_valid_buf(buf) then
    for _, c in ipairs(vim.lsp.get_clients({ bufnr = buf, method = method })) do
      if not seen[c.id] then
        seen[c.id] = true
        table.insert(clients, c)
      end
    end
  end
  if method == "workspace/symbol" then
    for _, c in ipairs(vim.lsp.get_clients({ method = method })) do
      if not seen[c.id] then
        seen[c.id] = true
        table.insert(clients, c)
      end
    end
  end
  return clients
end

local function normalize_workspace_symbols(raw_list, root)
  local out = {}
  local seen = {}
  for _, sym in ipairs(raw_list or {}) do
    local loc = sym.location
    if loc and loc.uri then
      local fname = vim.uri_to_fname(loc.uri)
      local start = (loc.range and loc.range.start) or { line = 0, character = 0 }
      local line = start.line or 0
      local col = start.character or 0
      local container = (sym.containerName and sym.containerName ~= "") and (sym.containerName .. ".") or ""
      local display = container .. (sym.name or "")
      local dedup = string.format("%s:%d:%s", fname, line, display)
      if not seen[dedup] then
        seen[dedup] = true
        table.insert(out, {
          name = sym.name or "",
          display = display,
          kind = sym.kind or 13,
          fname = fname,
          line = line,
          col = col,
          loc_label = string.format("%s:%d", rel_path(fname, root), line + 1),
        })
      end
    end
  end
  return out
end

local function flatten_doc_symbols(raw_list, fname, out, prefix)
  for _, sym in ipairs(raw_list or {}) do
    local name = sym.name or ""
    local display = prefix ~= "" and (prefix .. "." .. name) or name
    local range = sym.selectionRange or sym.range or (sym.location and sym.location.range)
    local start = (range and range.start) or { line = 0, character = 0 }
    local line = start.line or 0
    local col = start.character or 0
    table.insert(out, {
      name = name,
      display = display,
      kind = sym.kind or 13,
      fname = fname,
      line = line,
      col = col,
      loc_label = string.format(":%d", line + 1),
    })
    if sym.children and #sym.children > 0 then
      flatten_doc_symbols(sym.children, fname, out, display)
    end
  end
end

local function query_workspace_symbols(query)
  local clients = get_lsp_clients("workspace/symbol", state.source_buf)
  if #clients == 0 then
    state.results = {}
    state.positions = {}
    render_results()
    return
  end

  state.req_id = state.req_id + 1
  local my_req = state.req_id
  local collected = {}
  local pending = #clients

  for _, client in ipairs(clients) do
    client:request("workspace/symbol", { query = query }, function(err, result)
      if not state.is_open or state.req_id ~= my_req then
        return
      end
      if not err and type(result) == "table" then
        for _, item in ipairs(normalize_workspace_symbols(result, state.root)) do
          table.insert(collected, item)
        end
      end
      pending = pending - 1
      if pending <= 0 then
        vim.schedule(function()
          if not state.is_open or state.req_id ~= my_req then
            return
          end
          state.all_symbols = collected
          apply_symbol_filter(collected, query)
        end)
      end
    end, state.source_buf)
  end
end

local function update_filter(immediate)
  if not is_valid_buf(state.prompt_buf) then
    return
  end

  local raw = api.nvim_buf_get_lines(state.prompt_buf, 0, 1, false)[1] or ""
  local query = vim.trim(raw)
  if query == state.last_query then
    return
  end
  state.last_query = query

  if state.mode == "files" then
    if query == "" then
      local limit = math.min(#state.all_files, MAX_RESULTS)
      state.results = vim.list_slice(state.all_files, 1, limit)
      state.positions = {}
    else
      local matched = vim.fn.matchfuzzypos(state.all_files, query, { limit = MAX_RESULTS })
      state.results = matched[1] or {}
      state.positions = matched[2] or {}
    end
    state.selected = 1
    render_results()
  elseif state.mode == "document_symbols" then
    apply_symbol_filter(state.all_symbols, query)
  elseif state.mode == "workspace_symbols" then
    if state.debounce_timer then
      state.debounce_timer:stop()
    else
      state.debounce_timer = uv.new_timer()
    end
    if immediate then
      query_workspace_symbols(query)
    else
      -- Instant local re-filter while waiting for fresh LSP results
      if #state.all_symbols > 0 then
        apply_symbol_filter(state.all_symbols, query)
      end
      state.debounce_timer:start(60, 0, vim.schedule_wrap(function()
        if state.is_open and state.mode == "workspace_symbols" then
          query_workspace_symbols(query)
        end
      end))
    end
  end
end

local function move_selection(delta)
  if #state.results == 0 then
    return
  end
  state.selected = ((state.selected - 1 + delta) % #state.results) + 1
  render_results()
end

function M.close()
  if not state.is_open then
    return
  end
  state.is_open = false
  state.req_id = state.req_id + 1
  api.nvim_clear_autocmds({ group = augroup })

  if state.debounce_timer then
    state.debounce_timer:stop()
    state.debounce_timer:close()
    state.debounce_timer = nil
  end

  if vim.fn.mode():sub(1, 1) == "i" then
    vim.cmd("stopinsert")
  end

  for _, key in ipairs({ "prompt_win", "list_win" }) do
    if is_valid_win(state[key]) then
      pcall(api.nvim_win_close, state[key], true)
    end
    state[key] = nil
  end
  state.prompt_buf = nil
  state.list_buf = nil

  if is_valid_win(state.target_win) then
    pcall(api.nvim_set_current_win, state.target_win)
  end
end

local function open_selected(split_cmd)
  if state.mode ~= "workspace_symbols" then
    update_filter(true)
  end
  local item = state.results[state.selected]
  if not item then
    M.close()
    return
  end

  local full, target_line, target_col
  if state.mode == "files" then
    full = state.root .. "/" .. item
  else
    full = item.fname
    target_line = item.line
    target_col = item.col
  end

  local editor_win = find_editor_win()
  M.close()

  if editor_win and is_valid_win(editor_win) then
    api.nvim_set_current_win(editor_win)
  end

  if split_cmd then
    vim.cmd(split_cmd .. " " .. vim.fn.fnameescape(full))
  else
    vim.cmd.edit(vim.fn.fnameescape(full))
  end

  if target_line then
    local max_line = api.nvim_buf_line_count(0)
    local row = math.max(1, math.min(target_line + 1, max_line))
    pcall(api.nvim_win_set_cursor, 0, { row, target_col or 0 })
    vim.cmd("normal! zz")
  end
end

local function open_ui(title)
  local width = math.min(math.floor(vim.o.columns * 0.76), 96)
  width = math.max(width, 44)
  local list_height = math.min(math.max(math.floor(vim.o.lines * 0.45), 8), 20)
  local total_height = list_height + 4
  local col = math.floor((vim.o.columns - width) / 2)
  local row = math.max(1, math.floor((vim.o.lines - total_height) / 2))

  state.prompt_buf = api.nvim_create_buf(false, true)
  vim.bo[state.prompt_buf].buftype = "nofile"
  vim.bo[state.prompt_buf].bufhidden = "wipe"
  vim.bo[state.prompt_buf].swapfile = false
  vim.bo[state.prompt_buf].filetype = "fuzzy"
  vim.b[state.prompt_buf].completion = false

  state.prompt_win = api.nvim_open_win(state.prompt_buf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = 1,
    style = "minimal",
    border = "rounded",
    title = title,
    title_pos = "center",
  })
  vim.wo[state.prompt_win].winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder"
  vim.wo[state.prompt_win].statuscolumn = "%#FuzzyPromptPrefix#> %*"

  state.list_buf = api.nvim_create_buf(false, true)
  vim.bo[state.list_buf].buftype = "nofile"
  vim.bo[state.list_buf].bufhidden = "wipe"
  vim.bo[state.list_buf].swapfile = false
  vim.bo[state.list_buf].modifiable = false
  vim.bo[state.list_buf].filetype = "fuzzy"

  state.list_win = api.nvim_open_win(state.list_buf, false, {
    relative = "editor",
    row = row + 3,
    col = col,
    width = width,
    height = list_height,
    style = "minimal",
    border = "rounded",
    focusable = false,
  })
  vim.wo[state.list_win].winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder"
  vim.wo[state.list_win].wrap = false

  state.is_open = true

  local function map(modes, lhs, rhs, desc)
    vim.keymap.set(modes, lhs, rhs, { buffer = state.prompt_buf, silent = true, nowait = true, desc = "Fuzzy: " .. desc })
  end

  map({ "i", "n" }, "<Down>", function() move_selection(1) end, "Next item")
  map({ "i", "n" }, "<Up>", function() move_selection(-1) end, "Previous item")
  map({ "i", "n" }, "<C-n>", function() move_selection(1) end, "Next item")
  map({ "i", "n" }, "<C-p>", function() move_selection(-1) end, "Previous item")
  map({ "i", "n" }, "<C-j>", function() move_selection(1) end, "Next item")
  map({ "i", "n" }, "<C-k>", function() move_selection(-1) end, "Previous item")
  map("n", "j", function() move_selection(1) end, "Next item")
  map("n", "k", function() move_selection(-1) end, "Previous item")

  map({ "i", "n" }, "<CR>", function() open_selected(nil) end, "Open selected")
  map({ "i", "n" }, "<C-v>", function() open_selected("vsplit") end, "Open in vertical split")
  map({ "i", "n" }, "<C-s>", function() open_selected("split") end, "Open in horizontal split")

  map({ "i", "n" }, "<Esc>", function() M.close() end, "Close fuzzy finder")
  map({ "i", "n" }, "<C-c>", function() M.close() end, "Close fuzzy finder")
  map("n", "q", function() M.close() end, "Close fuzzy finder")

  api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, {
    group = augroup,
    buffer = state.prompt_buf,
    callback = function()
      update_filter(false)
    end,
  })

  api.nvim_create_autocmd("BufLeave", {
    group = augroup,
    buffer = state.prompt_buf,
    callback = function()
      vim.schedule(function()
        M.close()
      end)
    end,
  })
end

function M.open(root_dir)
  if state.is_open then
    M.close()
    return
  end

  state.mode = "files"
  state.target_win = api.nvim_get_current_win()
  state.source_buf = api.nvim_get_current_buf()
  state.root = vim.fs.normalize(root_dir and root_dir ~= "" and vim.fn.fnamemodify(root_dir, ":p") or uv.cwd())
  if state.root ~= "/" and state.root:sub(-1) == "/" then
    state.root = state.root:sub(1, -2)
  end

  state.all_files = collect_files(state.root)
  state.results = {}
  state.positions = {}
  state.selected = 1
  state.last_query = nil

  open_ui(" Find Files ")
  update_filter(true)
  vim.cmd("startinsert")
end

function M.workspace_symbols()
  if state.is_open then
    M.close()
    return
  end

  local editor_win = find_editor_win() or api.nvim_get_current_win()
  local src_buf = api.nvim_win_get_buf(editor_win)
  local clients = get_lsp_clients("workspace/symbol", src_buf)
  if #clients == 0 then
    vim.notify("No LSP with workspace/symbol attached (open a code file or install an LSP via :Mason)", vim.log.levels.WARN)
    return
  end

  state.mode = "workspace_symbols"
  state.target_win = api.nvim_get_current_win()
  state.source_buf = src_buf
  state.root = vim.fs.normalize(uv.cwd() or "")
  if state.root ~= "/" and state.root:sub(-1) == "/" then
    state.root = state.root:sub(1, -2)
  end

  state.all_symbols = {}
  state.results = {}
  state.positions = {}
  state.selected = 1
  state.last_query = nil

  open_ui(" Workspace Symbols ")
  render_results()
  update_filter(true)
  vim.cmd("startinsert")
end

function M.document_symbols()
  if state.is_open then
    M.close()
    return
  end

  local editor_win = find_editor_win() or api.nvim_get_current_win()
  local src_buf = api.nvim_win_get_buf(editor_win)
  local clients = get_lsp_clients("textDocument/documentSymbol", src_buf)
  if #clients == 0 then
    vim.notify("No LSP with documentSymbol attached to current buffer", vim.log.levels.WARN)
    return
  end

  state.mode = "document_symbols"
  state.target_win = api.nvim_get_current_win()
  state.source_buf = src_buf
  state.root = vim.fs.normalize(uv.cwd() or "")
  state.all_symbols = {}
  state.results = {}
  state.positions = {}
  state.selected = 1
  state.last_query = nil

  open_ui(" Document Symbols ")
  render_results()
  vim.cmd("startinsert")

  local fname = api.nvim_buf_get_name(src_buf)
  local params = vim.lsp.util.make_text_document_params(src_buf)
  state.req_id = state.req_id + 1
  local my_req = state.req_id

  clients[1]:request("textDocument/documentSymbol", { textDocument = params }, function(err, result)
    if not state.is_open or state.req_id ~= my_req then
      return
    end
    if not err and type(result) == "table" then
      local flat = {}
      flatten_doc_symbols(result, fname, flat, "")
      vim.schedule(function()
        if not state.is_open or state.req_id ~= my_req then
          return
        end
        state.all_symbols = flat
        state.last_query = nil
        update_filter(true)
      end)
    end
  end, src_buf)
end

function M.setup()
  set_highlights()

  api.nvim_create_autocmd("ColorScheme", {
    group = api.nvim_create_augroup("UserFuzzyHighlights", { clear = true }),
    callback = set_highlights,
  })

  api.nvim_create_user_command("FindFiles", function(opts)
    M.open(opts.args)
  end, { nargs = "?", complete = "dir", desc = "Fuzzy find files in workspace" })

  api.nvim_create_user_command("FindSymbols", function()
    M.workspace_symbols()
  end, { desc = "Fuzzy search functions/variables across workspace (LSP)" })

  api.nvim_create_user_command("FindDocSymbols", function()
    M.document_symbols()
  end, { desc = "Fuzzy search functions/variables in current file (LSP)" })

  vim.keymap.set("n", "<C-p>", function()
    M.open()
  end, { silent = true, desc = "Fuzzy find files" })

  vim.keymap.set("n", "<leader>f", function()
    M.open()
  end, { silent = true, desc = "Fuzzy find files" })

  vim.keymap.set("n", "<C-t>", function()
    M.workspace_symbols()
  end, { silent = true, desc = "Fuzzy search workspace symbols (LSP)" })

  vim.keymap.set("n", "<leader>s", function()
    M.workspace_symbols()
  end, { silent = true, desc = "Fuzzy search workspace symbols (LSP)" })

  vim.keymap.set("n", "<leader>d", function()
    M.document_symbols()
  end, { silent = true, desc = "Fuzzy search current file symbols (LSP)" })
end

return M
