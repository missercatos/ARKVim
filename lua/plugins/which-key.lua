-- which-key 插件行为微调
return {
  {
    "folke/which-key.nvim",
    optional = true,
    opts = {
      -- LeetCode 缓冲区里只显示 LeetCode 自己的 buffer-local 按键，
      -- 避免外部编辑器/ LazyVim 的 space 菜单混进来。
      filter = function(mapping)
        local buf = vim.api.nvim_get_current_buf()
        local ok, extra = pcall(require, "arkvim.leetcode_extra")
        if ok and extra.is_leetcode_buffer() then
          return mapping.buffer ~= nil and mapping.buffer == buf
        end
        -- Runoob 阅读器 / 书架缓冲区内只显示自己的 buffer-local 按键，
        -- 避免 LazyVim/普通编辑器的 space 菜单混进来。
        if vim.b[buf].runoob_buffer then
          return mapping.buffer ~= nil and mapping.buffer == buf
        end
        return true
      end,
      plugins = {
        -- 关闭按下 `"` / `<C-r>` 时的阻塞式寄存器菜单。
        -- 该菜单会在按键读取循环里等待输入，看起来就像编辑器卡住、光标消失；
        -- 需要浏览寄存器用 <leader>s"（Snacks picker，非阻塞）即可。
        registers = false,
      },
    },
  },
}
