-- which-key 插件行为微调
return {
  {
    "folke/which-key.nvim",
    optional = true,
    opts = {
      -- LeetCode / Runoob 缓冲区只展示自己的 buffer-local 按键，
      -- 但始终保留 <leader>? 提示入口，避免过滤后没有任何 <Space> 前缀映射，
      -- 导致按 Space 退化成普通模式向右移动。
      filter = function(mapping)
        local buf = vim.api.nvim_get_current_buf()
        local local_only = vim.b[buf].runoob_buffer == true
        if not local_only then
          local ok, extra = pcall(require, "arkvim.leetcode_extra")
          if ok then
            local ok2, res = pcall(extra.is_leetcode_buffer)
            local_only = ok2 and res == true
          end
        end
        if local_only then
          return (mapping.buffer ~= nil and mapping.buffer == buf)
            or mapping.desc == "Buffer Keymaps (which-key)"
            or mapping.lhs == "<leader>?"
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
