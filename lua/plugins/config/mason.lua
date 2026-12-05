-- Plugin specs are evaluated before the theme cache exists on a fresh clone.
pcall(dofile, vim.g.base46_cache .. "mason")

return {
  PATH = "prepend",
  log_level = vim.log.levels.ERROR,
  registries = {
    "file:" .. vim.fs.joinpath(vim.fn.stdpath "config", "lua", "registry"),
    "github:mason-org/mason-registry",
  },
}
