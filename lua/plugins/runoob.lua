return {
  {
    dir = vim.fn.expand("~/Projects/runoob.nvim"),
    name = "runoob.nvim",
    lazy = true,
    cmd = { "Runoob", "RunoobFile", "RunoobTree" },
    keys = {
      { "<leader>rr", "<cmd>Runoob<cr>", desc = "Runoob 阅读器" },
      { "<leader>rc", "<cmd>RunoobFile<cr>", desc = "打开/新建代码文件" },
    },
    init = function()
      vim.cmd("cnoreabbrev <silent> runoob Runoob")
    end,
    opts = {},
    config = function(_, opts)
      require("runoob").setup(opts)
    end,
  },
}
