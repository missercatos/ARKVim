local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazypath) then
  local lazyrepo = "https://github.com/folke/lazy.nvim.git"
  local out = vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=stable", lazyrepo, lazypath })
  if vim.v.shell_error ~= 0 then
    vim.api.nvim_echo({
      { "Failed to clone lazy.nvim:\n", "ErrorMsg" },
      { out, "WarningMsg" },
      { "\nPress any key to exit..." },
    }, true, {})
    vim.fn.getchar()
    os.exit(1)
  end
end
vim.opt.rtp:prepend(lazypath)

local spec = {
  { "LazyVim/LazyVim", import = "lazyvim.plugins" },
  {
    "LazyVim/LazyVim",
    opts = {
      -- 配色方案由 ~/.config/nvim/config.lua 的 theme.colorscheme 决定
      colorscheme = function()
        require("arkvim.theme").apply_colorscheme()
      end,
    },
  },
}

if vim.fn.executable("clangd") == 1 then
  table.insert(spec, { import = "lazyvim.plugins.extras.lang.clangd" })
end
if vim.fn.executable("rustc") == 1 then
  table.insert(spec, { import = "lazyvim.plugins.extras.lang.rust" })
end
if vim.fn.executable("python3") == 1 then
  table.insert(spec, { import = "lazyvim.plugins.extras.lang.python" })
end
if vim.fn.executable("node") == 1 then
  table.insert(spec, { import = "lazyvim.plugins.extras.lang.typescript" })
end
if vim.fn.executable("go") == 1 then
  table.insert(spec, { import = "lazyvim.plugins.extras.lang.go" })
end
if vim.fn.executable("docker") == 1 or vim.fn.executable("docker-compose") == 1 then
  table.insert(spec, { import = "lazyvim.plugins.extras.lang.docker" })
end
if vim.fn.executable("nix") == 1 or vim.fn.executable("nixd") == 1 or vim.fn.executable("nil") == 1 then
  table.insert(spec, { import = "lazyvim.plugins.extras.lang.nix" })
end

table.insert(spec, { import = "lazyvim.plugins.extras.dap.core" })
table.insert(spec, { import = "lazyvim.plugins.extras.test.core" })

table.insert(spec, { import = "plugins" })

-- 早期 setup：依赖首个 buffer 的 BufEnter/BufReadPost 检测，必须尽早注册
require("arkvim.watcher").setup()
require("arkvim.hints").setup() -- 内部会 require arkvim.project + arkvim.capabilities
-- elisp：注册 .el 文件类型 + 补全（需在首个 buffer 检测文件类型前）
require("arkvim.elisp").setup()
-- 匹配括号上的“第二光标”块（只注册 autocmd，几乎无启动开销）
require("arkvim.bracket_cursor").setup()
-- 函数体内不同变量使用不同淡色（基于 LSP semantic tokens）
require("arkvim.variable_colors").setup()
-- LaTeX：tex 文件里的编译键、保存自动编译、右侧内嵌 PDF 预览
require("arkvim.latex").setup()
-- 音频/视频：打开时自动交给外部 mpv 播放
require("arkvim.player").setup()

-- 仅注册键位的模块延迟到 VeryLazy，省启动时间（VeryLazy 紧随启动后触发）
vim.api.nvim_create_autocmd("User", {
  pattern = "VeryLazy",
  once = true,
  callback = function()
    require("arkvim.build").setup()
    require("arkvim.cangjie").setup()
    require("arkvim.gitgraph").setup()
    require("arkvim.preview").setup()
    require("arkvim.modules").setup()
    require("arkvim.api").setup()
    require("arkvim.git").setup()
    -- 光标拖影仅注册命令和键位，不再自动加载插件；用 :ArkTrail on / <leader>us 手动开启
    require("arkvim.smear").setup()
    -- 目录跳转：<leader>pu 上一级 / <leader>pE 进入项目 / <leader>pw 回工作区 / :ArkCd
    require("arkvim.dirs").setup()
    -- 调试：<leader>dR 调试整个项目 / :ArkDebug（补 Kotlin 等缺失的 DAP 配置）
    require("arkvim.dap").setup()
    -- Markdown 渲染控制：<leader>fm 手动开关，插入模式自动关闭
    require("arkvim.markdown_render").setup()
  end,
})

require("lazy").setup({
  spec = spec,
  defaults = {
    lazy = true,
    version = false,
  },
  install = { colorscheme = { "tokyonight" } },
  checker = {
    enabled = true,
    notify = false,
  },
    performance = {
      cache = {
        enabled = true,
      },
      rtp = {
        disabled_plugins = {
          "gzip",
          "tarPlugin",
          "tohtml",
          "tutor",
          "zipPlugin",
          "netrwPlugin", -- oil takes over directory editing
        },
      },
    },
})

-- 普通保存不自动格式化；仅在保存并退出（:wq/:x/:wqa/:xa/ZZ）时自动格式化
require("arkvim.format").setup()
