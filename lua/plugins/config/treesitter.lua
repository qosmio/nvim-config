pcall(function()
  dofile(vim.g.base46_cache .. "syntax")
  dofile(vim.g.base46_cache .. "treesitter")
end)

local M = {}

local ensure_installed = {
  "bash",
  "html",
  "javascript",
  "json",
  "kconfig",
  "lua",
  "make",
  "markdown",
  "markdown_inline",
  "python",
  "toml",
  "vim",
  "vimdoc",
  "yaml",
  "zsh",
}

local filetype_languages = {
  ["yaml.ansible"] = "yaml",
  ["yaml.docker-compose"] = "yaml",
}

local perf = require "plugins.config.perf"
local utils = require "utils"

local slow_host = perf.is_slow_host()
local disable_treesitter_host = slow_host and not perf.is_openwrt()
local installing_parsers = {}
local pending_buffer_retries = {}
local setup_done = false

---@class UserTreesitterInstallTask
---@field wait fun(self: UserTreesitterInstallTask, timeout: integer): boolean?

---@class UserTreesitterBackend
---@field setup fun(options: table)
---@field install fun(parsers: string[]): UserTreesitterInstallTask? # Only the modern API returns a task.
---@field update? fun(parsers?: string[], options?: table): UserTreesitterInstallTask
---@field indentexpr? fun(): integer

---@type UserTreesitterBackend?
local backend

-- The frozen master branch and the rewritten main branch expose different APIs.
---@return UserTreesitterBackend?
local function treesitter_backend()
  if backend then
    return backend
  end
  local ok, ts = pcall(require, "nvim-treesitter")
  if not ok then
    return nil
  end
  if type(ts.install) == "function" then
    backend = ts
  else
    backend = {
      setup = function(options)
        vim.opt.runtimepath:prepend(options.install_dir)
        require("nvim-treesitter.configs").setup {
          parser_install_dir = options.install_dir,
        }
      end,
      install = function(parsers)
        require("nvim-treesitter.install").ensure_installed(parsers)
      end,
    }
  end
  return backend
end

local function can_install_parsers()
  if slow_host then
    return false
  end

  local os_info = utils.get_os_info() or nil
  if os_info and os_info.id == "openwrt" then
    return false
  end

  return vim.fn.executable "cc" == 1
    or vim.fn.executable "gcc" == 1
    or vim.fn.executable "clang" == 1
end

local function to_set(values)
  local set = {}
  for _, value in ipairs(values) do
    set[value] = true
  end
  return set
end

local function language_for_buffer(bufnr)
  local filetype = vim.bo[bufnr].filetype
  if filetype == "" then
    return nil
  end

  if filetype_languages[filetype] then
    return filetype_languages[filetype]
  end

  local ok, lang = pcall(vim.treesitter.language.get_lang, filetype)
  if ok and lang then
    return lang
  end

  local base_filetype = filetype:match "^[^.]+"
  if base_filetype and base_filetype ~= filetype then
    ok, lang = pcall(vim.treesitter.language.get_lang, base_filetype)
    if ok and lang then
      return lang
    end
    return base_filetype
  end

  return filetype
end

local function missing_parsers(parsers)
  return vim.tbl_filter(function(parser)
    local ok, loaded = pcall(vim.treesitter.language.add, parser)
    return not (ok and loaded)
  end, parsers)
end

local function parser_installed(parser)
  if #missing_parsers { parser } == 0 then
    installing_parsers[parser] = nil
    return true
  end

  return false
end

local function install_parsers(nvim_treesitter, parsers, opts)
  if not nvim_treesitter or not opts.auto_install or #parsers == 0 then
    return
  end

  local requested = {}
  for _, parser in ipairs(parsers) do
    if not installing_parsers[parser] then
      installing_parsers[parser] = true
      table.insert(requested, parser)
    end
  end

  if #requested > 0 then
    local ok, err = pcall(nvim_treesitter.install, requested)
    if not ok then
      for _, parser in ipairs(requested) do
        installing_parsers[parser] = nil
      end
      vim.notify("Treesitter parser installation failed: " .. tostring(err), vim.log.levels.WARN)
    end
  end
end

local function configure_filetype_languages()
  vim.treesitter.language.register("bash", "sh")
  vim.treesitter.language.register("javascript", { "javascriptreact", "jsx", "js" })
  vim.treesitter.language.register("json", "jsonc")
end

local function enable_regex_syntax(bufnr)
  local filetype = vim.bo[bufnr].filetype
  local function apply()
    if
      vim.api.nvim_buf_is_valid(bufnr)
      and vim.bo[bufnr].filetype == filetype
      and filetype ~= ""
    then
      vim.bo[bufnr].syntax = filetype
    end
  end

  apply()
  vim.schedule(apply)
end

local function uses_additional_regex(lang, opts)
  local value = opts.additional_vim_regex_highlighting
  if value == true then
    return true
  end

  if type(value) ~= "table" then
    return false
  end

  return value[lang] == true or vim.tbl_contains(value, lang)
end

local enable_for_buffer

local function retry_enable_for_buffer(bufnr, lang, opts)
  local max_attempts = opts.install_retry_count or 0
  if not opts.auto_install or max_attempts <= 0 then
    return
  end

  local key = ("%d:%s"):format(bufnr, lang)
  if pending_buffer_retries[key] then
    return
  end

  pending_buffer_retries[key] = 0

  local function retry()
    vim.defer_fn(function()
      if not vim.api.nvim_buf_is_valid(bufnr) then
        pending_buffer_retries[key] = nil
        return
      end

      if parser_installed(lang) then
        pending_buffer_retries[key] = nil
        enable_for_buffer(bufnr, opts)
        return
      end

      pending_buffer_retries[key] = pending_buffer_retries[key] + 1
      if pending_buffer_retries[key] < max_attempts then
        retry()
      else
        pending_buffer_retries[key] = nil
        installing_parsers[lang] = nil
      end
    end, opts.install_retry_ms or 1000)
  end

  retry()
end

enable_for_buffer = function(bufnr, opts)
  if disable_treesitter_host or not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end

  local lang = language_for_buffer(bufnr)
  if not lang or not opts.enabled_languages[lang] or perf.disable_treesitter(lang, bufnr) then
    return
  end

  local nvim_treesitter = (opts.auto_install or opts.indent) and treesitter_backend() or nil
  if not parser_installed(lang) then
    if uses_additional_regex(lang, opts) then
      enable_regex_syntax(bufnr)
    end
    install_parsers(nvim_treesitter, { lang }, opts)
    retry_enable_for_buffer(bufnr, lang, opts)
    return
  end

  local ok, err = pcall(vim.treesitter.start, bufnr, lang)
  if not ok then
    if tostring(err):find("Parser could not be created", 1, true) then
      if uses_additional_regex(lang, opts) then
        enable_regex_syntax(bufnr)
      end
      install_parsers(nvim_treesitter, { lang }, opts)
      retry_enable_for_buffer(bufnr, lang, opts)
      return
    end
    error(err)
  end

  if uses_additional_regex(lang, opts) then
    enable_regex_syntax(bufnr)
  end

  if opts.indent and nvim_treesitter then
    vim.bo[bufnr].indentexpr = nvim_treesitter.indentexpr
        and "v:lua.require'nvim-treesitter'.indentexpr()"
      or "nvim_treesitter#indent()"
  end
end

local opts = {
  install_dir = vim.fn.stdpath "data" .. "/site",
  ensure_installed = can_install_parsers() and ensure_installed or {},
  enabled_languages = to_set(ensure_installed),
  auto_install = can_install_parsers(),
  indent = not slow_host,
  additional_vim_regex_highlighting = true,
  install_retry_count = 60,
  install_retry_ms = 1000,
}

function M.setup(_, user_opts)
  if setup_done then
    return
  end
  setup_done = true

  local merged = vim.tbl_deep_extend("force", opts, user_opts or {})

  local ts = (merged.auto_install or merged.indent) and treesitter_backend() or nil
  if ts then
    ts.setup { install_dir = merged.install_dir }
    if merged.auto_install then
      if ts.update then
        require("plugins.config.treesitter_bootstrap").ensure_parsers(ts, merged.ensure_installed)
      else
        -- Help-tag generation can run before the async parser installs finish.
        if not parser_installed "vimdoc" then
          require("nvim-treesitter.install").ensure_installed_sync { "vimdoc" }
        end
        install_parsers(ts, missing_parsers(merged.ensure_installed), merged)
      end
    end
  end

  configure_filetype_languages()

  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("UserTreesitterStart", { clear = true }),
    callback = function(args)
      enable_for_buffer(args.buf, merged)
    end,
  })

  enable_for_buffer(vim.api.nvim_get_current_buf(), merged)
end

function M.build()
  if not opts.auto_install then
    return
  end
  local ts = treesitter_backend()
  if not ts then
    return
  end
  ts.setup { install_dir = opts.install_dir }
  if ts.update then
    require("plugins.config.treesitter_bootstrap").ensure_parsers(ts, opts.ensure_installed)
  else
    vim.cmd "TSUpdateSync"
  end
end

M.opts = opts

return M
