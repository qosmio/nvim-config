local M = {}
local api = vim.api
local active
local dismissed
local key_namespace = api.nvim_create_namespace "UserDiagnosticFloatKeys"

local function position()
  return {
    api.nvim_get_current_win(),
    api.nvim_get_current_buf(),
    unpack(api.nvim_win_get_cursor(0)),
  }
end

local function float_options()
  local win = active and active.position[1] or api.nvim_get_current_win()
  return {
    border = "single",
    -- These are limits, not fixed dimensions: short messages stay compact.
    max_width = math.max(1, math.min(80, math.floor(api.nvim_win_get_width(win) * 0.7))),
    max_height = math.max(1, math.min(12, math.floor(api.nvim_win_get_height(win) * 0.4))),
  }
end

function M.configure()
  vim.diagnostic.config {
    virtual_text = false,
    virtual_lines = false,
    float = float_options,
  }
end

local function close()
  local popup = active
  active = nil
  if popup then
    dismissed = popup.position
    if api.nvim_win_is_valid(popup.win) then
      api.nvim_win_close(popup.win, true)
    end
  end
end

function M.setup()
  close()
  dismissed = nil
  M.configure()
  local group = api.nvim_create_augroup("UserDiagnosticFloat", { clear = true })

  api.nvim_create_autocmd("CursorHold", {
    group = group,
    callback = function()
      if active or vim.deep_equal(dismissed, position()) then
        return
      end
      for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
        if api.nvim_win_get_config(win).relative ~= "" then
          return
        end
      end
      -- Keep conflict gutter signs while showing ordinary warnings on the same line.
      local namespaces
      local conflicts = package.loaded["git-conflict"]
      if conflicts and conflicts.positions() then
        namespaces = {}
        for id, ns in pairs(vim.diagnostic.get_namespaces()) do
          if ns.name ~= "git-conflict" then
            table.insert(namespaces, id)
          end
        end
      end
      local origin = position()
      local view = vim.fn.winsaveview()
      local buf, win = vim.diagnostic.open_float {
        scope = "line",
        namespace = namespaces,
        focusable = true,
        focus = false,
        -- Manage the lifecycle here so entering the float does not close it.
        close_events = {},
      }
      if win then
        active = { win = win, buf = buf, position = origin, view = view }
      end
    end,
  })

  api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "InsertEnter", "BufHidden" }, {
    group = group,
    callback = function(args)
      local moved = args.event == "CursorMoved" or args.event == "CursorMovedI"
      if
        active
        and api.nvim_get_current_win() ~= active.win
        and (not moved or not vim.deep_equal(active.position, position()))
      then
        close()
      end
      if dismissed and not vim.deep_equal(dismissed, position()) then
        dismissed = nil
      end
    end,
  })

  api.nvim_create_autocmd({ "VimResized", "WinResized" }, {
    group = group,
    callback = function()
      if not active or not api.nvim_win_is_valid(active.win) then
        return
      end
      local opts = float_options()
      local width = 1
      local lines = api.nvim_buf_get_lines(active.buf, 0, -1, false)
      for _, line in ipairs(lines) do
        width = math.max(width, vim.fn.strdisplaywidth(line))
      end
      width = math.min(width, opts.max_width)
      if api.nvim_win_get_width(active.win) ~= width then
        api.nvim_win_set_config(active.win, { width = width })
      end
      local height =
        api.nvim_win_text_height(active.win, { start_row = 0, end_row = #lines - 1 }).all
      height = math.min(height, opts.max_height)
      if api.nvim_win_get_height(active.win) ~= height then
        api.nvim_win_set_config(active.win, { height = height })
      end
    end,
  })

  api.nvim_create_autocmd("WinLeave", {
    group = group,
    callback = function()
      local popup = active
      if not popup then
        return
      end
      vim.schedule(function()
        if active == popup and api.nvim_get_current_win() ~= popup.win then
          close()
        end
      end)
    end,
  })

  api.nvim_create_autocmd("WinScrolled", {
    group = group,
    callback = function()
      if active then
        local delta = vim.v.event[tostring(active.position[1])]
        if delta and api.nvim_win_is_valid(active.position[1]) then
          local view = api.nvim_win_call(active.position[1], vim.fn.winsaveview)
          if
            view.topline ~= active.view.topline
            or view.leftcol ~= active.view.leftcol
            or view.skipcol ~= active.view.skipcol
          then
            close()
          end
        end
      end
    end,
  })

  api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(args)
      if active and tonumber(args.match) == active.win then
        dismissed = active.position
        active = nil
      end
    end,
  })

  local escape = api.nvim_replace_termcodes("<Esc>", true, false, true)
  local mouse_keys = {}
  for _, key in ipairs {
    "<LeftMouse>",
    "<RightMouse>",
    "<MiddleMouse>",
    "<ScrollWheelUp>",
    "<ScrollWheelDown>",
    "<ScrollWheelLeft>",
    "<ScrollWheelRight>",
  } do
    mouse_keys[api.nvim_replace_termcodes(key, true, false, true)] = true
  end
  vim.on_key(function(key, typed)
    local popup = active
    if not popup then
      return
    end
    local outside_click = mouse_keys[key] and vim.fn.getmousepos().winid ~= popup.win
    if key == escape or typed == escape or outside_click then
      -- on_key runs before input processing; do not close windows during it.
      vim.schedule(function()
        if active == popup then
          close()
        end
      end)
    end
  end, key_namespace)
end

return M
