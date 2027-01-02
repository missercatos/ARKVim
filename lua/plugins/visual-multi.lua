return {
  {
    "mg979/vim-visual-multi",
    lazy = true,
    keys = {
      { "<C-n>", mode = { "n", "x" }, desc = "多光标：添加下一个匹配" },
      { "<M-j>", mode = { "n", "x" }, desc = "多光标：向下加光标" },
      { "<M-k>", mode = { "n", "x" }, desc = "多光标：向上加光标" },
    },
    init = function()
      vim.g.VM_default_mappings = 1
      vim.g.VM_mouse_mappings = 0
      vim.g.VM_setstatusline = 0
      vim.g.VM_silent_exit = 1
      vim.g.VM_quit_after_leaving_insert_mode = 1
      vim.g.VM_maps = {
        ["Add Cursor Down"] = "<M-j>",
        ["Add Cursor Up"] = "<M-k>",
      }
    end,
  },
}
