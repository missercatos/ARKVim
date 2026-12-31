-- runoob.nvim：菜鸟教程内置联网阅读器（本地插件：~/Projects/runoob.nvim）
return {
  {
    dir = vim.fn.expand("~/Projects/runoob.nvim"),
    name = "runoob.nvim",
    lazy = false,
    opts = {},
    config = function(_, opts)
      require("runoob").setup(opts)
    end,
  },
}
