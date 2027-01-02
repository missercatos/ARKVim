-- 仓颉语言支持：仅打开 Cangjie 文件或调用相关命令时加载
return {
  {
    "ide4cj/cangjie.nvim",
    lazy = true,
    ft = { "cangjie" },
    cmd = { "CjlsInstall", "CjlsExpandMacro" },
    init = function()
      vim.g.cjls_version = "v0.6.0"
      vim.filetype.add({ pattern = { [".*%.cj%.macrocall"] = "cangjie" } })
      local sdk = vim.fn.expand("~/.local/share/cangjie/current/cangjie")
      local wrappers = vim.fn.expand("~/.local/share/cangjie/wrappers")
      local cjls_bin = vim.fn.stdpath("data") .. "/cjls/bin"
      local arch = (vim.uv or vim.loop).os_uname().machine
      vim.lsp.config("cjls", {
        cmd_env = {
          CANGJIE_HOME = sdk,
          PATH = wrappers .. ":" .. cjls_bin .. ":" .. (vim.env.PATH or ""),
          LD_LIBRARY_PATH = string.format("%s/runtime/lib/linux_%s_cjnative:%s/tools/lib", sdk, arch, sdk),
        },
        settings = { cjls = { cangjieHome = sdk } },
      })
    end,
  },
  {
    "nvim-treesitter/nvim-treesitter",
    opts = function(_, opts)
      vim.list_extend(opts.ensure_installed, { "cangjie" })
    end,
  },
}
