local M = {}

local function cli_available()
  if vim.fn.executable "tree-sitter" ~= 1 then
    return false
  end
  local result = vim.system({ "tree-sitter", "--version" }, { text = true }):wait()
  local version = result.code == 0 and vim.version.parse(result.stdout or "")
  return version and vim.version.ge(version, { 0, 26, 1 }) or false
end

-- Use Mason's platform-specific release binaries, including on a fresh clone.
function M.ensure_cli()
  local mason = require "mason"
  if not mason.has_setup then
    mason.setup()
  end
  if cli_available() then
    return
  end

  vim.notify "Installing the Tree-sitter CLI with Mason..."
  local registry = require "mason-registry"
  local ok, err = registry.refresh()
  assert(ok, "Unable to refresh the Mason registry: " .. tostring(err))
  local package = registry.get_package "tree-sitter-cli"
  if not package:is_installing() then
    package:install()
  end
  assert(
    vim.wait(120000, function()
      return not package:is_installing()
    end, 50),
    "Timed out installing the Tree-sitter CLI"
  )
  assert(cli_available(), "Tree-sitter CLI installation failed; see :MasonLog")
end

-- Update legacy installations before loading any parser, then install missing
-- languages and queries. Both operations are no-ops once everything is current.
function M.ensure_parsers(ts, languages)
  M.ensure_cli()

  local wanted = {}
  for _, lang in ipairs(languages) do
    wanted[lang] = true
  end
  local available = {}
  for _, lang in ipairs(ts.get_available()) do
    available[lang] = true
  end
  for _, path in ipairs(vim.api.nvim_get_runtime_file("parser/*", true)) do
    if path:match "%.so$" or path:match "%.dll$" or path:match "%.dylib$" then
      local lang = vim.fn.fnamemodify(path, ":t:r")
      if available[lang] then
        wanted[lang] = true
      end
    end
  end

  local options = { max_jobs = 4 }
  assert(ts.update(nil, options):wait(300000), "Tree-sitter parser update failed")
  assert(
    ts.install(vim.tbl_keys(wanted), options):wait(300000),
    "Tree-sitter parser installation failed"
  )
end

return M
