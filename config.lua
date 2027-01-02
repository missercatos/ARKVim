-- ARKVIM 用户配置（主题 / 编辑器 / 格式化都在这里改）
--
-- 修改后重启 Neovim 生效。
return {
  -- 主题配色
  theme = {
    -- 主题色板：读取 ~/.config/nvim/themes/<name>
    -- 可选：amber / cachyos / eva / gruvbox / miku / mocha / nord / sakura /
    --       solarized_dark / sunset / tokyonight / tricolor / aurora / ember /
    --       phosphor（荧光纯绿电子风）
    palette = "tokyonight",

    -- Neovim 基础配色方案（可选 tokyonight-night / tokyonight-storm /
    -- tokyonight-moon / tokyonight-day / catppuccin-mocha / phosphor 等）
    colorscheme = "tokyonight-moon",

    -- 透明背景："auto" 在 kitty 下透明；也可以写 true / false
    transparent = "auto",

    -- 不透明模式下的背景色：默认纯黑 "#000000"
    -- 也可以写颜色 "#1e1e2e"，或主题名 "mocha" / "tokyonight" /
    -- "catppuccin-mocha" 等（主题名读取 themes/<name> 的 background）
    background = "tokyonight",

    -- 是否跟随系统浅色/深色模式（DMS）
    follow_system = true,

    -- 光标颜色："auto" 读 kitty 配置，也可以直接写 "#rrggbb"
    cursor_color = "auto",
    cursor_text_color = "auto",

    -- 公共自定义高亮（注释/行号/幽灵文本等）
    colors = {
      comment = "#aeb6c2",
      constant = "#c2a878",
      cursorline = "#1f2335",
      ghost = "#8a94a8",
      linenr = "#b8c0cc",
      unused = "#96a1b8",
    },
  },

  -- 编辑器基础设置
  editor = {
    leader = " ",
    expandtab = true,
    tabstop = 2,
    shiftwidth = 2,
    number = true,
    relativenumber = true,
    wrap = false,
    scrolloff = 4,
    timeoutlen = 300,
    ttimeoutlen = 10,
    blink_cursor = true,
    blink_on = 500,
    blink_off = 500,
  },

  -- 格式化策略
  format = {
    -- 自动格式化已关闭；手动格式化快捷键 <leader>cf
    timeout_ms = 10000,
  },
}
