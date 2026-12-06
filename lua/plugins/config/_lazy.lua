local function is_openwrt_host()
  local ok, utils = pcall(require, "utils")
  local os_info = ok and utils.get_os_info() or nil
  return os_info and os_info.id == "openwrt"
end

return {
  defaults = { lazy = true },
  install = {
    -- Avoid startup installs on thin OpenWrt workspaces; lazy can crash while
    -- rewriting lazy-lock.json for branchless/detached plugin checkouts.
    missing = not is_openwrt_host(),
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
