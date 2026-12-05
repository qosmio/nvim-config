local M = {}
local api = vim.api
local checking = false
local review_win

local function available_updates(registry)
  local names = registry.get_installed_package_names()
  table.sort(names)
  local updates = {}
  for _, name in ipairs(names) do
    local pkg = registry.get_package(name)
    local current = pkg:get_installed_version()
    local latest = pkg:get_latest_version()
    if
      current
      and latest
      and current ~= latest
      and not pkg:is_installing()
      and not pkg:is_uninstalling()
    then
      local from = vim.version.parse(current, { strict = true })
      local to = vim.version.parse(latest, { strict = true })
      if
        (not from or not to or vim.version.lt(from, to)) and pkg:is_installable { version = latest }
      then
        table.insert(updates, { pkg = pkg, current = current, latest = latest })
      end
    end
  end
  return updates
end

local function review(updates)
  local footer = " Enter/y update all   Esc/n cancel "
  local lines = {}
  local width = #footer
  for _, update in ipairs(updates) do
    local line = ("%s  %s -> %s"):format(update.pkg.name, update.current, update.latest)
    table.insert(lines, line)
    width = math.max(width, vim.fn.strdisplaywidth(line))
  end
  width = math.min(width, math.max(1, vim.o.columns - 4))
  local height = math.min(#lines, math.max(1, vim.o.lines - 6))
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  local win = api.nvim_open_win(buf, true, {
    relative = "editor",
    row = math.floor((vim.o.lines - height - 2) / 2),
    col = math.floor((vim.o.columns - width - 2) / 2),
    width = width,
    height = height,
    style = "minimal",
    border = "single",
    title = " Mason updates ",
    footer = footer,
  })
  review_win = win
  local function close()
    api.nvim_win_close(win, true)
  end
  local function install()
    close()
    for _, update in ipairs(updates) do
      local pkg = update.pkg
      if
        not pkg:is_installing()
        and not pkg:is_uninstalling()
        and pkg:get_installed_version() == update.current
      then
        pkg:install(
          { version = update.latest },
          vim.schedule_wrap(function(ok)
            if ok then
              vim.notify(("Updated %s to %s"):format(pkg.name, update.latest))
            else
              vim.notify(
                "Mason failed to update " .. pkg.name .. ". See :MasonLog",
                vim.log.levels.ERROR
              )
            end
          end)
        )
      end
    end
  end
  for _, key in ipairs { "y", "<CR>" } do
    vim.keymap.set("n", key, install, { buffer = buf })
  end
  for _, key in ipairs { "n", "q", "<Esc>" } do
    vim.keymap.set("n", key, close, { buffer = buf })
  end
end

function M.check()
  if review_win and api.nvim_win_is_valid(review_win) then
    api.nvim_set_current_win(review_win)
    return
  end
  if checking then
    return
  end
  local registry = require "mason-registry"
  checking = true
  vim.notify "Checking for Mason updates..."
  registry.update(vim.schedule_wrap(function(ok)
    checking = false
    if not ok then
      vim.notify("Mason registry update failed. See :MasonLog", vim.log.levels.ERROR)
      return
    end
    local updates = available_updates(registry)
    if #updates == 0 then
      vim.notify "No Mason updates available"
      return
    end
    review(updates)
  end))
end

return M
