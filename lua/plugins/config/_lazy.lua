local function is_openwrt_host()
  local ok, utils = pcall(require, "utils")
  local os_info = ok and utils.get_os_info() or nil
  return os_info and os_info.id == "openwrt"
end

local data = vim.fn.stdpath "data"
local root = data .. "/lazy"
local lockfile = vim.fn.stdpath "config" .. "/lazy-lock.json"
local install_missing = not is_openwrt_host()
local modern = vim.fn.has "nvim-0.12" == 1
local profile = data .. "/refactor-" .. (modern and "main" or "master")
local treesitter_api = modern and "config.lua" or "configs.lua"

-- lazy.nvim loads installed plugins before :Lazy sync can reconcile them.
-- Give incompatible checkouts (and their lockfile pins) a separate installation.
if install_missing and (
  vim.uv.fs_stat(profile)
  or not vim.uv.fs_stat(root .. "/git-conflict.nvim/lua/git-conflict/commands.lua")
  or not vim.uv.fs_stat(root .. "/nvim-treesitter/lua/nvim-treesitter/" .. treesitter_api)
) then
  root = profile .. "/lazy"
  lockfile = profile .. "/lazy-lock.json"
end

return {
  root = root,
  lockfile = lockfile,
  defaults = { lazy = true },
  install = {
    -- Avoid startup installs on thin OpenWrt workspaces; lazy can crash while
    -- rewriting lazy-lock.json for branchless/detached plugin checkouts.
    missing = install_missing,
    colorscheme = { "nvchad" },
  },

  ui = {
    icons = {
      ft = "",
      lazy = "󰂠 ",
      loaded = "",
      not_loaded = "",
    },
  },

  performance = {
    rtp = {
      -- Keep distro parser directories available to :helptags on first install.
      reset = false,
      disabled_plugins = {
        "2html_plugin",
        "tohtml",
        "getscript",
        "getscriptPlugin",
        "gzip",
        "logipat",
        "netrw",
        "netrwPlugin",
        "netrwSettings",
        "netrwFileHandlers",
        "matchit",
        "tar",
        "tarPlugin",
        "rrhelper",
        "spellfile_plugin",
        "vimball",
        "vimballPlugin",
        "zip",
        "zipPlugin",
        "tutor",
        "rplugin",
        "syntax",
        "synmenu",
        "optwin",
        "compiler",
        "bugreport",
        "ftplugin",
      },
    },
  },
}
