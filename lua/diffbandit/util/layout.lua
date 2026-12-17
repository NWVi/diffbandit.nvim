-- Shared window-layout idioms: the unfocusable-window opener, the canonical
-- winhl strings, and the per-pane-role window option tables used by the
-- diff session, merge, folder, and commit panel layouts.
local M = {}

-- Open a helper window (gutter, overview sidecar, status header) that should
-- not take focus. Older Neovim versions reject focusable/mouse for splits, so
-- fall back to a plain split when the first attempt fails.
function M.open_unfocusable_win(buf, anchor_win, opts)
  return M.open_helper_win(buf, anchor_win, vim.tbl_extend("force", opts or {}, { focusable = false }))
end

-- Open a mouse-inert helper split; `opts.focusable` (default false) decides
-- whether winnr() and wincmd may land on it.
function M.open_helper_win(buf, anchor_win, opts)
  if not buf then
    return nil
  end
  opts = opts or {}
  local base = {
    split = opts.split or "right",
    win = anchor_win,
    width = opts.width,
    height = opts.height,
  }
  local ok, win = pcall(vim.api.nvim_open_win, buf, false, vim.tbl_extend("force", base, {
    focusable = opts.focusable == true,
    mouse = false,
  }))
  if ok then
    return win
  end
  return vim.api.nvim_open_win(buf, false, base)
end


-- Screen box of a window, winbar included, in 1-based screen cells.
local function win_box(win)
  local info = vim.fn.getwininfo(win)[1]
  return {
    top = info.winrow,
    bottom = info.winrow + (info.winbar or 0) + info.height - 1,
    left = info.wincol,
    right = info.wincol + info.width - 1,
  }
end

-- wincmd direction that leads from box `from` to box `to`.
local function direction_between(from, to)
  if to.right < from.left then
    return "h"
  elseif to.left > from.right then
    return "l"
  elseif to.bottom < from.top then
    return "k"
  end
  return "j"
end

-- Nearest split past `box` in `direction` that spans line or column `anchor`.
local function neighbor(box, direction, anchor)
  local best, best_box
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_get_config(win).relative == "" then
      local b = win_box(win)
      local spans = (direction == "h" or direction == "l")
          and b.top <= anchor and anchor <= b.bottom
        or b.left <= anchor and anchor <= b.right
      local closer
      if direction == "h" then
        closer = b.right < box.left and (not best_box or b.right > best_box.right)
      elseif direction == "l" then
        closer = b.left > box.right and (not best_box or b.left < best_box.left)
      elseif direction == "k" then
        closer = b.bottom < box.top and (not best_box or b.bottom > best_box.bottom)
      else
        closer = b.top > box.bottom and (not best_box or b.top < best_box.top)
      end
      if spans and closer then
        best, best_box = win, b
      end
    end
  end
  return best, best_box
end

-- Where focus goes after moving from `from` into helper `win`; `from` at the edge.
function M.step_past_helper(win, from, is_helper, redirect)
  if not (from and from ~= win and vim.api.nvim_win_is_valid(from) and vim.api.nvim_win_is_valid(win))
      or is_helper(from) then
    return nil
  end
  local from_box, box = win_box(from), win_box(win)
  local direction = direction_between(from_box, box)
  local redirected = redirect and redirect(win, direction)
  if redirected and vim.api.nvim_win_is_valid(redirected) then
    return redirected
  end
  local anchor = (direction == "h" or direction == "l")
      and math.max(from_box.top, box.top)
    or math.max(from_box.left, box.left)
  local next_win
  repeat
    next_win, box = neighbor(box, direction, anchor)
  until not next_win or not is_helper(next_win)
  return next_win or from
end

--- Key for the parts of a tabpage's layout DiffBandit does not own: the
--- editor size plus every foreign split window (file trees, quickfix, …) with
--- its size. Owned windows contribute only their id, so resizing them (the
--- user dragging the separator between the source panes, or DiffBandit's own
--- relayout) leaves the key alone, while opening, closing, or resizing a
--- foreign window changes it. Floats are ignored.
function M.foreign_layout_key(tabpage, owned)
  if not (tabpage and vim.api.nvim_tabpage_is_valid(tabpage)) then
    return nil
  end
  local is_owned = {}
  for _, win in pairs(owned or {}) do
    is_owned[win] = true
  end
  local parts = { vim.o.columns .. "x" .. vim.o.lines }
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tabpage)) do
    if vim.api.nvim_win_get_config(win).relative == "" then
      if is_owned[win] then
        parts[#parts + 1] = tostring(win)
      else
        parts[#parts + 1] = win .. ":" .. vim.api.nvim_win_get_width(win)
          .. "x" .. vim.api.nvim_win_get_height(win)
      end
    end
  end
  return table.concat(parts, ",")
end

local split = "VertSplit:DiffBanditSplit,WinSeparator:DiffBanditSplit"
local hidden_split = "VertSplit:DiffBanditHiddenSplit,WinSeparator:DiffBanditHiddenSplit"

M.winhl = {
  split = split,
  hidden_split = hidden_split,
  source = split .. ",CursorLine:DiffBanditCursorLine,SignColumn:DiffBanditSignColumn",
  hidden_source = hidden_split .. ",CursorLine:DiffBanditCursorLine,SignColumn:DiffBanditSignColumn",
  gutter = "Normal:DiffBanditConnectorContext,NormalNC:DiffBanditConnectorContext,"
    .. "WinBar:DiffBanditConnectorContext,WinBarNC:DiffBanditConnectorContext,"
    .. split .. ",CursorLine:DiffBanditCursorLine",
  hidden_gutter = "Normal:DiffBanditConnectorContext,NormalNC:DiffBanditConnectorContext,"
    .. "WinBar:DiffBanditConnectorContext,WinBarNC:DiffBanditConnectorContext,"
    .. hidden_split .. ",CursorLine:DiffBanditCursorLine",
  overview = "Normal:DiffBanditOverviewContext,NormalNC:DiffBanditOverviewContext,"
    .. "WinBar:DiffBanditOverviewContext,WinBarNC:DiffBanditOverviewContext,"
    .. hidden_split .. ",CursorLine:DiffBanditCursorLine",
  status = "Normal:DiffBanditStatus,NormalNC:DiffBanditStatus,"
    .. "StatusLine:DiffBanditStatusLine,StatusLineNC:DiffBanditStatusLine,"
    .. "WinBar:DiffBanditStatus,WinBarNC:DiffBanditStatus,"
    .. split .. ",CursorLine:DiffBanditStatus",
  panel = split .. ",Normal:DiffBanditStatus,NormalNC:DiffBanditStatus,CursorLine:DiffBanditCursorLine",
}

M.win_opts = {}

--- Window-local 'fillchars' for windows whose separator is hidden
--- (winhl.hidden_split): the user's global fillchars with a blank `vert`.
--- DiffBanditHiddenSplit alone paints the glyph fg = bg, which only hides it
--- when the background is opaque; a transparent theme would show the glyph in
--- the reference colour over the terminal background.
function M.hidden_separator_fillchars()
  local chars = vim.opt_global.fillchars:get()
  chars.vert = " "
  local parts = {}
  for key, value in pairs(chars) do
    parts[#parts + 1] = key .. ":" .. value
  end
  table.sort(parts)
  return table.concat(parts, ",")
end

-- Source/content pane: cursorline on, no gutter columns. 'scrolloff' -1 defers
-- to the user's global value, which diff and merge navigation allow for
-- (nvim.jump_context, nvim.scrolloff_rows).
function M.win_opts.source(winhl, overrides)
  local opts = {
    number = false,
    relativenumber = false,
    cursorline = true,
    wrap = false,
    signcolumn = "no",
    scrolloff = -1,
    sidescrolloff = 0,
    -- Borrowed buffers can carry these from a native diff window.
    diff = false,
    scrollbind = false,
    cursorbind = false,
    foldmethod = "manual",
    foldenable = false,
    winhl = winhl or M.winhl.source,
  }
  if overrides then
    opts = vim.tbl_extend("force", opts, overrides)
  end
  return opts
end

-- Fixed-width helper pane (number gutters, connectors, overview sidecars).
-- `hide_separator` blanks the window's right separator: the two separators
-- between the number panes and the connector core, which the connector
-- renderers bridge (connector/bridge.lua, or the Kitty image) so a route
-- runs straight from a triangle into the core.
function M.win_opts.gutter(winhl, hide_separator)
  if hide_separator then
    local opts = M.win_opts.gutter(winhl or M.winhl.hidden_gutter)
    opts.fillchars = M.hidden_separator_fillchars()
    return opts
  end
  return {
    number = false,
    relativenumber = false,
    list = false,
    cursorline = false,
    wrap = false,
    signcolumn = "no",
    foldcolumn = "0",
    scrolloff = 0,
    sidescrolloff = 0,
    scrollbind = false,
    cursorbind = false,
    winfixwidth = true,
    winhl = winhl or M.winhl.gutter,
  }
end

-- DiffBandit places its helper windows (gutters, connectors, overviews,
-- headers) itself. A native bind would drag one off the rows it belongs to,
-- so keep 'scrollbind' and 'cursorbind' off the windows `is_helper` names
-- whenever something such as `:windo set scrollbind` turns them on.
function M.keep_helpers_unbound(augroup, is_helper)
  vim.api.nvim_create_autocmd("OptionSet", {
    group = augroup,
    pattern = { "scrollbind", "cursorbind" },
    callback = function(event)
      if vim.v.option_command == "setglobal" then
        return
      end
      local win = vim.api.nvim_get_current_win()
      if vim.wo[win][event.match] and is_helper(win) then
        vim.api.nvim_set_option_value(event.match, false, { scope = "local", win = win })
      end
    end,
  })
end

-- One-line status header above a pane.
function M.win_opts.header(winhl)
  return {
    number = false,
    relativenumber = false,
    list = false,
    cursorline = false,
    wrap = false,
    signcolumn = "no",
    foldcolumn = "0",
    scrollbind = false,
    cursorbind = false,
    winfixheight = true,
    statusline = " ",
    winhl = winhl or M.winhl.status,
  }
end

-- Commit-panel nav/commit windows.
function M.win_opts.panel()
  return {
    number = false,
    relativenumber = false,
    list = false,
    cursorline = true,
    wrap = false,
    signcolumn = "no",
    foldcolumn = "0",
    winfixwidth = true,
    winhl = M.winhl.panel,
  }
end

return M
