local cfg = function(mod)
  return require("plugins.config." .. mod)
end

local completion = require "plugins.config.completion"
local perf = require "plugins.config.perf"
local treesitter = cfg "treesitter"

-- local lang = function(mod)
--   return "registry." .. mod
-- end

-- Most Mason packages share their executable's name.
local formatter_packages = {
  ["cmake-format"] = "cmakelang",
  crossplane = "crossplane-ng",
  stylua = "stylua-ng",
}

local function ensure_buffer_tools(bufnr)
  local conform = require "conform"
  local missing = {}
  for _, name in ipairs(conform.list_formatters_for_buffer(bufnr)) do
    local config = conform.get_formatter_config(name, bufnr)
    if config and not config.format then
      local info = conform.get_formatter_info(name, bufnr)
      if vim.fn.executable(info.command) == 0 then
        table.insert(missing, formatter_packages[info.command] or info.command)
      end
    end
  end
  if vim.bo[bufnr].filetype == "sh" and vim.fn.executable "shellcheck" == 0 then
    table.insert(missing, "shellcheck")
  end
  if #missing == 0 then
    return
  end

  local registry = require "mason-registry"
  registry.refresh(vim.schedule_wrap(function()
    for _, name in ipairs(missing) do
      local found, pkg = pcall(registry.get_package, name)
      if not found then
        local message = name == "rustfmt" and "Install rustfmt with rustup component add rustfmt"
          or ("Mason could not find %s. See :MasonLog"):format(name)
        vim.notify_once(message, vim.log.levels.WARN)
      elseif not pkg:is_installed() and not pkg:is_installing() and not pkg:is_uninstalling() then
        pkg:install({}, vim.schedule_wrap(function(ok)
          if not ok then
            vim.notify(("Mason failed to install %s. See :MasonLog"):format(name), vim.log.levels.ERROR)
          end
        end))
      end
    end
  end))
end

local plugins = {
  {
    "nvchad/base46",
    lazy = false,
    priority = 1000,
    build = function()
      -- On first install, nvconfig arrives with the UI in a later install round.
      -- The config hook below builds the initial cache after that round.
      if vim.uv.fs_stat(vim.g.base46_cache .. "defaults") then
        require("base46").load_all_highlights()
      end
    end,
    config = function()
      if not vim.uv.fs_stat(vim.g.base46_cache .. "defaults") then
        require("base46").load_all_highlights()
      end
    end,
  },
  -- stylua: ignore start
  -- { "lukas-reineke/indent-blankline.nvim", enabled = false },
  { "windwp/nvim-autopairs",               enabled = false },
  { "mason-org/mason.nvim", dependencies = { "nvchad/base46" }, opts = cfg "mason" },
  { "lewis6991/gitsigns.nvim",             opts = cfg "gitsigns" },
  -- stylua: ignore end
  {
    "nvim-treesitter/nvim-treesitter",
    init = function()
      if perf.is_openwrt() then
        treesitter.setup(nil, treesitter.opts)
      end
    end,
    -- The legacy query handlers on master are incompatible with Neovim 0.12+.
    branch = vim.fn.has "nvim-0.12" == 1 and "main" or "master",
    lazy = false,
    dependencies = { "mason-org/mason.nvim" },
    opts = treesitter.opts,
    build = treesitter.build,
    config = treesitter.setup,
  },
  {
    "numToStr/Comment.nvim",
    event = "VeryLazy",
    dependencies = {
      "JoosepAlviste/nvim-ts-context-commentstring",
    },
    opts = function(_, opts)
      require("ts_context_commentstring").setup {
        enable_autocmd = false,
      }
      opts.ignore = "^$"
      local context_comment =
        require("ts_context_commentstring.integrations.comment_nvim").create_pre_hook()
      opts.pre_hook = function(ctx)
        -- Neovim 0.12 can return nil for a missing parser. Comment.nvim
        -- otherwise tries to walk that parser before using 'commentstring'.
        if ctx.ctype == require("Comment.utils").ctype.linewise then
          local ok, parser = pcall(vim.treesitter.get_parser, 0)
          if not ok or not parser then
            return require("Comment.ft").get(vim.bo.filetype, ctx.ctype) or vim.bo.commentstring
          end
        end
        return context_comment(ctx)
      end
    end,
  },
  { "folke/which-key.nvim", enabled = true },
  {
    "qosmio/alternate-toggler",
    branch = "fix-tbl_add_reverse_lookup",
    event = { "VimEnter" },
    config = function()
      require("alternate-toggler").setup {
        alternates = {
          ["no"] = "yes",
        },
      }
    end,
  },
  { "chr4/nginx.vim", ft = "nginx" },
  {
    "nvimtools/none-ls.nvim",
    dependencies = {
      "nvim-lua/plenary.nvim",
      "gbprod/none-ls-shellcheck.nvim",
    },
    event = { "BufReadPre", "BufNewFile" },
    config = function()
      require("null-ls").setup(cfg "null_ls")
    end,
  },
  { "lambdalisue/suda.vim", event = { "VeryLazy" } },
  -- copilot
  {
    "zbirenbaum/copilot.lua",
    enabled = completion.copilot_node_available,
    cmd = "Copilot",
    build = ":Copilot auth",
    config = function(_, opts)
      require("copilot").setup(opts)
    end,
    opts = function()
      return require "plugins.config.copilot"
    end,
  },
  {
    "andrewwillette/copilot-cmp",
    -- "zbirenbaum/copilot-cmp",
    enabled = (completion.is "cmp" or completion.is "blink")
      and completion.copilot_completion_enabled(),
    event = { "BufReadPost", "BufNewFile", "InsertEnter" },
    config = function(_, opts)
      local copilot_cmp = require "copilot_cmp"
      copilot_cmp.setup(opts)
      vim.api.nvim_create_autocmd("LspAttach", {
        callback = function(args)
          local client = vim.lsp.get_client_by_id(args.data.client_id)
          if client and client.name == "copilot" then
            copilot_cmp._on_insert_enter {}
          end
        end,
      })
    end,
    dependencies = {
      "zbirenbaum/copilot.lua",
      "saghen/blink.compat",
    },
  },
  { "cmcaine/vim-uci", ft = { "uci" } },
  {
    "nvim-treesitter/nvim-treesitter-context",
    enabled = not perf.is_slow_host(),
    event = "VeryLazy",
    opts = {
      enable = true,
      max_lines = 1,
      mode = "cursor", -- Line used to calculate context. Choices: 'cursor', 'topline'
      separator = nil, -- Separator between context and content. Should be a single character string, like '-'.
    },
  },
  {
    "stevearc/conform.nvim",
    cmd = { "ConformInfo" },
    init = function()
      if not perf.is_openwrt() then
        vim.api.nvim_create_autocmd("FileType", {
          group = vim.api.nvim_create_augroup("MasonFormatters", { clear = true }),
          callback = function(event)
            if vim.bo[event.buf].buftype == "" then
              ensure_buffer_tools(event.buf)
            end
          end,
        })
      end
    end,
    opts = cfg "conform",
  },
  {
    "WhoIsSethDaniel/mason-tool-installer.nvim",
    dependencies = { "mason-org/mason.nvim" },
    enabled = not perf.is_slow_host(),
    event = "VeryLazy",
    opts = cfg "mason_tool_installer",
  },
  {
    "sindrets/diffview.nvim",
    dependencies = "nvim-lua/plenary.nvim",
    cmd = { "DiffviewOpen", "DiffviewFileHistory" },
    event = { "VeryLazy" },
    config = function()
      cfg("diffview").post()
    end,
  },
  {
    "saghen/blink.compat",
    enabled = completion.is "blink",
    version = "2.*",
    lazy = true,
    opts = {
      impersonate_nvim_cmp = true,
    },
  },
  {
    "saghen/blink.cmp",
    enabled = completion.is "blink",
    version = "1.*",
    event = { "InsertEnter", "CmdlineEnter" },
    dependencies = {
      "rafamadriz/friendly-snippets",
      "saghen/blink.compat",
      "Shougo/deol.nvim",
      {
        "tamago324/cmp-zsh",
        config = function()
          require("cmp_zsh").setup {
            zshrc = false,
            filetypes = { "deoledit", "zsh" },
          }
        end,
      },
    },
    opts = cfg "blink",
    config = function(_, opts)
      require("blink.cmp").setup(opts)
      require("plugins.config.blink_highlights").apply()
    end,
  },
  {
    "hrsh7th/nvim-cmp",
    enabled = completion.is "cmp",
    event = { "InsertEnter", "CmdlineEnter" },
    dependencies = {
      { "hrsh7th/cmp-nvim-lsp" },
      { "hrsh7th/cmp-nvim-lua" },
      { "hrsh7th/cmp-buffer" },
      { "hrsh7th/cmp-cmdline" },
      {
        "windwp/nvim-autopairs",
        opts = cfg "autopairs",
        config = function(_, opts)
          require("nvim-autopairs").setup(opts)
          -- setup cmp for autopairs
          local cmp_autopairs = require "nvim-autopairs.completion.cmp"
          require("cmp").event:on("confirm_done", cmp_autopairs.on_confirm_done())
        end,
      },
      "https://codeberg.org/FelipeLema/cmp-async-path",
      "hrsh7th/cmp-nvim-lsp-document-symbol",
      "hrsh7th/cmp-nvim-lsp-signature-help",
      "hrsh7th/cmp-calc",
      "dmitmel/cmp-cmdline-history",
      "ray-x/cmp-treesitter",
      { "lukas-reineke/cmp-under-comparator" },
      { "onsails/lspkind-nvim" },
      {
        "tamago324/cmp-zsh",
        config = function()
          require("cmp_zsh").setup {
            zshrc = false,
            filetypes = { "deoledit", "zsh" },
          }
        end,
      },
    },
    config = function()
      require("cmp").setup((cfg "cmp").opts)
      require("plugins.config.cmp").setup()
    end,
  },
  {
    "neovim/nvim-lspconfig",
    event = { "BufReadPre", "BufNewFile" },
    config = function()
      require("plugins.lsp.servers").setup()
    end,
  },
  {
    "konradmalik/git-conflict.nvim",
    event = "BufRead",
    config = function()
      require("plugins.config.git_conflict").setup()
    end,
  },
  {
    "echasnovski/mini.align",
    event = { "CursorHold", "CursorHoldI" },
    config = function(_, opts)
      require("mini.align").setup(opts)
    end,
    opts = {
      mappings = {
        start = "gb",
        start_with_preview = "gB",
      },
    },
    keys = {
      { "gb", mode = { "n", "x" } },
      { "gB", mode = { "n", "x" } },
    },
  },
  {
    "folke/lazydev.nvim",
    enabled = perf.lua_dev_enabled(),
    ft = "lua", -- only load on lua files
    opts = {
      enabled = function(root)
        return perf.should_enable_lua_dev(root)
      end,
      library = {
        require("lazy.core.config").options.root .. "/ui/nvchad_types",
        -- See the configuration section for more details
        { path = "/usr/share/lua/5.1", words = { "ngx" } },
      },
    },
  },
  {
    "andymass/vim-matchup",
    enabled = not perf.is_slow_host(),
    event = { "CursorHold", "CursorHoldI", "VeryLazy" },
    dependencies = { "nvim-treesitter/nvim-treesitter" },
    keys = { "%", "[" },
    cmd = { "MatchupWhereAmI" },
    init = function()
      vim.g.matchup_matchparen_deferred = 1
      vim.g.matchup_matchparen_hi_surround_always = 1
      vim.g.matchup_matchparen_deferred_show_delay = 100
      vim.g.matchup_matchparen_deferred_hide_delay = 1000
      vim.g.matchup_matchparen_offscreen = { method = "popup" }
      vim.g.matchup_transmute_enabled = 0
    end,
    config = function()
      vim.cmd [[nnoremap <c-s-k> :<c-u>MatchupWhereAmI?<cr>]]
      vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile", "BufEnter" }, {
        group = vim.api.nvim_create_augroup("MatchupBufferLimits", { clear = true }),
        callback = function(args)
          local buf = args.buf
          if not vim.api.nvim_buf_is_valid(buf) then
            return
          end
          local filetype = vim.bo[buf].filetype
          local fsize = vim.fn.getfsize(vim.api.nvim_buf_get_name(buf))
          if fsize > 500000 or filetype ~= "html" then
            vim.b[buf].matchup_matchparen_enabled = 0
            vim.b[buf].matchup_enabled = 0
          else
            vim.b[buf].matchup_matchparen_enabled = 1
            vim.b[buf].matchup_enabled = 1
          end
        end,
      })
    end,
  },
  {
    "mfussenegger/nvim-ansible",
    init = function()
      cfg "ansible"
    end,
    config = function()
      require "ansible"
    end,
  },
}

return plugins
