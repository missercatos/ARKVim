-- which-key 插件行为微调
return {
  {
    "folke/which-key.nvim",
    optional = true,
    opts = {
      plugins = {
        -- 关闭按下 `"` / `<C-r>` 时的阻塞式寄存器菜单。
        -- 该菜单会在按键读取循环里等待输入，看起来就像编辑器卡住、光标消失；
        -- 需要浏览寄存器用 <leader>s"（Snacks picker，非阻塞）即可。
        registers = false,
      },
    },
  },
}
