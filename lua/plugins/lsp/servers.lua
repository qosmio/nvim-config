local M = {}

local servers = {
  "bashls",
  "basedpyright",
  "pyrefly",
  "biome",
  "clangd",
  "lua_ls",
  "ts_ls",
}

function M.setup()
  local defaults = require "nvchad.configs.lspconfig"
  dofile(vim.g.base46_cache .. "lsp")
  require("nvchad.lsp").diagnostic_config()
  require("utils.diagnostic_float").configure()
  vim.lsp.config("*", { capabilities = defaults.capabilities, on_init = defaults.on_init })
  vim.api.nvim_create_autocmd("LspAttach", {
    group = vim.api.nvim_create_augroup("UserLspAttach", { clear = true }),
    callback = function(args)
      defaults.on_attach(vim.lsp.get_client_by_id(args.data.client_id), args.buf)
    end,
  })

  -- NvChad.defaults() enables lua_ls before our root_dir is registered, which
  -- can attach a second server at a nested .stylua.toml. Enable only below.
  for _, server in ipairs(servers) do
    local ok, config = pcall(require, "plugins.lsp.servers." .. server)
    if ok then
      if type(config) ~= "table" then
        config = {}
      end

      local server_enabled = config.enabled ~= false
      local executable = config.cmd and config.cmd[1]
      if server_enabled and (not executable or vim.fn.executable(executable) == 1) then
        config = vim.tbl_extend("force", {}, config)
        config.enabled = nil
        vim.lsp.config(server, config)
        vim.lsp.enable(server)
      end
    else
      vim.notify("Failed to load LSP config for " .. server .. ": " .. config, vim.log.levels.ERROR)
    end
  end
end

return M
