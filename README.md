# ARKVIM

基于 LazyVim 的 Neovim 配置。

## 安装

要求：

- Neovim >= 0.9.0
- git
- 支持真彩色的终端（内置浏览器 / 图片渲染推荐 Kitty）

```bash
mv ~/.config/nvim ~/.config/nvim.bak
git clone https://github.com/missercatos/ARKVim.git ~/.config/nvim
nvim
```

首次启动会由 lazy.nvim 自动安装插件；也可以手动执行 `:Lazy sync`。

NixOS / home-manager 用法见 [`nix/README.md`](nix/README.md)。

## 常用快捷键

`<leader>` 是空格键；按 `<leader>` 会弹出 which-key 提示，按 `<leader>?` 查看当前 buffer 的全部快捷键。

### 文件、终端与编辑

| 快捷键 | 功能 |
|---|---|
| `<leader>e` / `<leader>E` | 文件树（项目根目录 / 当前目录） |
| `<leader>ff` / `<leader><space>` | 查找文件（Root Dir） |
| `<leader>fq` | 居中大终端浮窗（隐藏后再开保留会话） |
| `<leader>ft` | 底部终端（当前文件目录；无文件时用启动目录） |
| `<leader>fT` | 外部终端窗口 |
| `<leader>k` / `<leader>K` | 编译并运行当前文件（底部 / 外部终端） |
| `<leader>rc` | 打开或新建代码文件，可选择类型和 `~/...` 目录 |
| `<leader>o` / `<leader>O` | oil 文件管理器（当前目录 / cwd） |
| `-` | oil 打开上级目录 |
| `<leader>a` | 新建文件（普通 buffer 或文件树内） |
| `<leader>yd` | 复制当前行 / 选区（duplicate.nvim） |
| `<C-n>` | 多光标：选中后逐次添加下一个匹配 |
| `sa` / `sd` / `sr` | mini.surround 添加 / 删除 / 替换包围符 |

### 搜索、Git 与 AI

| 快捷键 | 功能 |
|---|---|
| `<leader><space>` / `<leader>ff` | 查找文件 |
| `<leader>/` 或 `<leader>sg` | 项目内全局搜索 |
| `<leader>gg` / `<leader>gG` | LazyGit（Git 根目录 / cwd） |
| `<leader>gl` / `<leader>gL` | Git Log（根目录 / cwd） |
| `<leader>gs` | Git Status |
| `<leader>gE` | 左侧 Git 提交图谱 |
| `<leader>Aa` | 打开 / 跳转 Agent buffer（`agent-buffer.nvim`） |
| `<leader>Al` / `<leader>Av` | 发送当前行 / 选中内容给 Agent |
| `<leader>An` / `<leader>Ar` / `<leader>Ak` | 新建 / 重启 / 终止 Agent |

### 构建、测试与调试

| 快捷键 | 功能 |
|---|---|
| `<leader>Bb` / `Br` / `Bt` / `Bc` | 构建 / 运行 / 测试 / 清理当前项目 |
| `<leader>Bw` / `<leader>BW` | 保存时自动重跑 build / test（watch） |
| `<leader>tw` / `<leader>tW` / `<leader>tq` | 实时测试：当前文件 / 整个项目 / 停止全部 |
| `<leader>dR` 或 `:ArkDebug` | 调试整个项目 |
| `<leader>pu` / `<leader>pE` / `<leader>pw` | 目录跳转：上一级 / 进入项目 / 回工作区 |

### Runoob、LeetCode 与媒体

| 快捷键 / 命令 | 功能 |
|---|---|
| `:Runoob` / `:runoob`，或 `<leader>rr` | 打开菜鸟教程阅读器 |
| `:RunoobFile` / `<leader>rc` | 打开或新建代码文件 |
| `:RunoobTree` | 打开 / 关闭 Runoob 教程书架 |
| Runoob 内 `<leader>e`、`<leader>ff`、`<leader>fF` | 书架目录树 / 当前教程章节 / 全部章节 |
| `:Leet` | 打开 LeetCode 刷题 |
| `<leader>cb` / `<leader>cB` | 内置浏览器打开 URL / 关闭 |
| `<leader>cp`（Markdown） | 用内置浏览器预览当前 Markdown |
| `:TerminalBrowser [url]` / `:TerminalBrowserClose` | 内置浏览器命令 |
| `:MediaPlay` | 用外部 mpv 重新播放当前音视频 |

打开音频或视频文件（mp3、flac、wav、mp4、mkv、webm 等）时，会自动启动外部 `mpv` 播放，Neovim 内只保留一个只读信息页；需要系统已安装 `mpv`。内置浏览器仅用于查看 HTML/Markdown 预览和文档，依赖 `terminal-browser` 与支持 Kitty graphics 的终端。

### 其他常用命令

| 命令 | 作用 |
|---|---|
| `:Lazy` | 插件管理 |
| `:checkhealth` | 检查 Neovim / 插件健康状态 |
| `:TerminalBrowser [url]` | 在内置浏览器中打开 URL 或本地 HTML |
| `:TerminalBrowserClose` | 关闭内置浏览器 |

| `:Runoob [url/path]` | 打开菜鸟教程页面 |
| `:Leet` | 进入 LeetCode |

## 配置

所有常用配置都在 `~/.config/nvim/config.lua`，修改后重启 Neovim 生效。

```lua
return {
  theme = {
    -- 色板：读取 themes/<name>，如 tokyonight / mocha / phosphor
    palette = "tokyonight",
    -- Neovim 配色方案，如 tokyonight-night / tokyonight-moon / catppuccin-mocha / phosphor
    colorscheme = "tokyonight-moon",
    transparent = "auto", -- "auto" / true / false
    background = "tokyonight", -- 不透明背景色（颜色或主题名）
    follow_system = true,
  },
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
  },
  format = {
    timeout_ms = 10000,
  },
}
```

### 更改主题

编辑 `~/.config/nvim/config.lua` 里的 `theme` 即可：

- 换整体色板：改 `theme.palette`（对应 `themes/<name>`）
- 换 Neovim 配色：改 `theme.colorscheme`
- 透明/不透明：改 `theme.transparent` 与 `theme.background`
- 编辑器选项、保存自动格式化策略也在同一个文件里

## 鸣谢

- [LazyVim](https://github.com/LazyVim/LazyVim)
- [tokyonight.nvim](https://github.com/folke/tokyonight.nvim)
- [snacks.nvim](https://github.com/folke/snacks.nvim)
- [terminal-browser](https://github.com/zenbu-labs/terminal-browser)
