local M = {}

-- Preserve each publisher's reports so a duplicate remains visible if the
-- publisher currently displaying it clears its diagnostics.
function M.setup()
  if M.installed then
    return
  end
  M.installed = true
  local set = vim.diagnostic.set
  local reset = vim.diagnostic.reset
  local reports = {}

  local function buffer(buf)
    return buf == 0 and vim.api.nvim_get_current_buf() or buf
  end

  local function render(buf)
    if not vim.api.nvim_buf_is_valid(buf) then
      reports[buf] = nil
      return
    end
    local seen = {}
    local namespaces = vim.tbl_keys(reports[buf] or {})
    table.sort(namespaces)
    for _, ns in ipairs(namespaces) do
      local report = reports[buf][ns]
      local unique = {}
      for _, diagnostic in ipairs(report.diagnostics) do
        local key = vim.json.encode {
          diagnostic.lnum,
          diagnostic.col,
          diagnostic.end_lnum or diagnostic.lnum,
          diagnostic.end_col or diagnostic.col,
          diagnostic.severity or vim.diagnostic.severity.ERROR,
          diagnostic.message,
          tostring(diagnostic.code or ""),
        }
        if not seen[key] then
          seen[key] = true
          unique[#unique + 1] = diagnostic
        end
      end
      set(ns, buf, unique, report.opts)
    end
  end

  vim.diagnostic.set = function(namespace, bufnr, diagnostics, opts)
    bufnr = buffer(bufnr)
    reports[bufnr] = reports[bufnr] or {}
    reports[bufnr][namespace] = { diagnostics = vim.deepcopy(diagnostics), opts = opts }
    render(bufnr)
  end

  vim.diagnostic.reset = function(namespace, bufnr)
    bufnr = bufnr and buffer(bufnr)
    local buffers = bufnr and { bufnr } or vim.tbl_keys(reports)
    for _, buf in ipairs(buffers) do
      if namespace then
        if reports[buf] then
          reports[buf][namespace] = nil
        end
      else
        reports[buf] = nil
      end
    end
    reset(namespace, bufnr)
    for _, buf in ipairs(buffers) do
      render(buf)
    end
  end

  vim.api.nvim_create_autocmd("BufWipeout", {
    group = vim.api.nvim_create_augroup("UserDiagnosticReports", { clear = true }),
    callback = function(args)
      reports[args.buf] = nil
    end,
  })
end

return M
