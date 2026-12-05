local M = {}

function M.setup()
  local conflict = require "git-conflict"
  local commands = require "git-conflict.commands"
  local conflict_ns = vim.api.nvim_create_namespace "git-conflict"
  -- Conflict backgrounds extend past EOL and cover Neovim's normal cursor line.
  local ns = vim.api.nvim_create_namespace "UserGitConflictCursorLine"
  vim.api.nvim_set_decoration_provider(ns, {
    on_win = function(_, win, buf)
      local positions = conflict.positions(buf)
      if positions and vim.wo[win].cursorline and vim.wo[win].cursorlineopt ~= "number" then
        local row = vim.api.nvim_win_get_cursor(win)[1] - 1
        for _, hunk in ipairs(positions) do
          if hunk.current.range_start <= row and row <= hunk.incoming.range_end then
            vim.api.nvim_buf_set_extmark(buf, ns, row, 0, {
              end_row = row + 1,
              hl_group = "CursorLine",
              hl_eol = true,
              priority = vim.hl.priorities.diagnostics,
              ephemeral = true,
            })
            break
          end
        end
      end
      return false
    end,
  })

  local mappings = {
    { { "co", "<leader>gcc" }, commands.buf_conflict_choose_current, "Choose current change" },
    { { "ct", "<leader>gci" }, commands.buf_conflict_choose_incoming, "Choose incoming change" },
    { { "cb", "<leader>gcb" }, commands.buf_conflict_choose_both, "Choose both changes" },
    { { "c0" }, commands.buf_conflict_choose_none, "Choose neither change" },
    { { "]x", "<leader>gcn" }, commands.buf_next_conflict, "Next conflict" },
    { { "[x", "<leader>gcp" }, commands.buf_prev_conflict, "Previous conflict" },
  }

  local group = vim.api.nvim_create_augroup("UserGitConflictMappings", { clear = true })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "GitConflict",
    callback = function(event)
      local buf = event.data.buf
      -- EOL labels should inherit their row's background, including CursorLine.
      local labels = vim.api.nvim_buf_get_extmarks(buf, conflict_ns, 0, -1, {
        type = "virt_text",
        details = true,
      })
      for _, mark in ipairs(labels) do
        local opts = mark[4]
        opts.id, opts.ns_id = mark[1], nil
        for _, chunk in ipairs(opts.virt_text) do
          chunk[2] = "Bold"
        end
        vim.api.nvim_buf_set_extmark(buf, conflict_ns, mark[2], mark[3], opts)
      end
      if vim.b[buf].conflict_keys_watched then
        return
      end
      vim.b[buf].conflict_keys_watched = true

      local mapped = false
      local function sync()
        local needed = conflict.positions(buf) ~= nil
        if needed == mapped then
          return
        end
        for _, mapping in ipairs(mappings) do
          for _, key in ipairs(mapping[1]) do
            if needed then
              vim.keymap.set("n", key, mapping[2], { buffer = buf, desc = mapping[3] })
            else
              vim.keymap.del("n", key, { buffer = buf })
            end
          end
        end
        mapped = needed
      end

      sync()
      -- The plugin refreshes on write. Also handle manual resolutions and undo.
      vim.api.nvim_create_autocmd("TextChanged", {
        group = group,
        buffer = buf,
        callback = function()
          conflict.refresh(buf)
          sync()
        end,
      })
      vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost" }, {
        group = group,
        buffer = buf,
        callback = sync,
      })
    end,
  })

  -- The plugin's defaults only set backgrounds. Apply the full theme groups
  -- after it loads so syntax colors cannot obscure the conflict text.
  local function apply_highlights()
    for name, style in pairs(require("highlights.hlo").theme.diff) do
      if vim.startswith(name, "GitConflict") then
        vim.api.nvim_set_hl(0, name, style)
      end
    end
  end
  apply_highlights()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("UserGitConflictColors", { clear = true }),
    callback = apply_highlights,
  })
  vim.diagnostic.config({ underline = false }, conflict_ns)
end

return M
