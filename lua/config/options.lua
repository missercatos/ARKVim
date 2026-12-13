-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here

if vim.env.DISPLAY == nil and vim.env.WAYLAND_DISPLAY == nil then
  vim.o.termguicolors = false
end

-- Esc 立刻生效（默认 50ms 会把终端里 bash 的 vi 普通模式切换拖慢半拍）
-- 只影响转义序列/键码的等待，不影响 leader 键的超时（那是 timeoutlen）。
vim.opt.ttimeoutlen = 10

-- 真实光标闪烁（配对括号的标记保持常亮，见 arkvim/bracket_cursor.lua）
-- 终端（kitty）还需要 cursor_blink_interval / cursor_stop_blinking_after 配合。
local BLINK_CURSOR = table.concat({
  "n-v-c-sm:block-blinkon500-blinkoff500-blinkwait500",
  "i-ci-ve:ver25-blinkon500-blinkoff500-blinkwait500",
  "r-cr-o:hor20-blinkon500-blinkoff500-blinkwait500",
  "t:block-blinkon500-blinkoff500-TermCursor",
}, ",")
vim.opt.guicursor = BLINK_CURSOR

-- Expose Mason's bin dir early: LazyVim's treesitter build auto-installs the
-- `tree-sitter` CLI through Mason at startup. If Mason's bin is not yet on
-- `PATH`, that install races with Mason's own config and repeatedly fails
-- with "Package is already installing".
--
-- Nix/NixOS（ARKVIM_NO_MASON=1）下跳过：工具由 Nix 提供，Mason 的通用二进制
-- 在 NixOS 上跑不了，前置进 PATH 反而会挤掉 Nix 的正常版本。
if vim.env.ARKVIM_NO_MASON ~= "1" then
  local mason_bin = vim.fn.stdpath("data") .. "/mason/bin"
  if vim.fn.isdirectory(mason_bin) == 1 and not vim.env.PATH:find(mason_bin, 1, true) then
    vim.env.PATH = mason_bin .. ":" .. vim.env.PATH
  end
end

-- 用户级工具（rust-analyzer 等）目录：从桌面/GUI 启动 nvim 时 fish 的 PATH 不一定继承
local local_bin = vim.fn.expand("~/.local/bin")
local sep = vim.fn.has("win32") == 1 and ";" or ":"
if vim.fn.isdirectory(local_bin) == 1 and not (vim.env.PATH or ""):find(local_bin, 1, true) then
  vim.env.PATH = local_bin .. sep .. (vim.env.PATH or "")
end

-- 战术终端（foot/alacritty）：准星光标拖影 + 快速响应 + 原生极简 UI
if vim.g.tactical then
  -- 光标拖影：cursorline(行) + cursorcolumn(列) 十字准星，配绿底高亮
  vim.opt.cursorcolumn = true
  -- 原生每窗状态栏（替代 lualine 图标条）
  vim.opt.laststatus = 2
  vim.opt.statusline = "%!v:lua.require('arkvim.tactical').stl()"
  -- 显眼块状光标
  vim.opt.guicursor = "n-v-c-i:block-blinkon500-blinkoff500-blinkwait500"
  -- bufferline 关闭后的缓冲区切换补位
  vim.keymap.set("n", "<S-h>", ":bprevious<CR>", { desc = "Prev Buffer" })
  vim.keymap.set("n", "<S-l>", ":bnext<CR>", { desc = "Next Buffer" })

  -- LazyVim 的 options 在插件 setup 时执行（晚于此文件），这里在 VimEnter 兜底覆盖
  vim.api.nvim_create_autocmd("VimEnter", {
    once = true,
    callback = function()
      vim.opt.smoothscroll = false -- 关平滑滚动，指哪打哪
      vim.opt.timeoutlen = 150 -- 前缀键快速响应
      vim.opt.updatetime = 100 -- 光标相关刷新更跟手
      vim.opt.redrawtime = 200 -- 大文件快速重绘
      vim.opt.matchtime = 3 -- 配对括号即时跳转
      vim.opt.lazyredraw = false -- 强制即时重绘
      vim.opt.scrolloff = 3
      vim.opt.cursorcolumn = true -- 十字准星（启动流程中可能被恢复逻辑覆盖）
      vim.opt.laststatus = 2
      vim.opt.winbar = "" -- 去 winbar 装饰
      vim.opt.guicursor = "n-v-c-i:block-blinkon500-blinkoff500-blinkwait500"
      -- 应用战术科学配色（覆盖晚于 colorscheme 应用的任何高亮）
      require("arkvim.tactical").apply()
    end,
  })
end

-- Light/Dark 跟随系统模式（深色=当前配色；浅色=白色化背景+深色字体）
vim.api.nvim_create_autocmd("VimEnter", {
  once = true,
  callback = function()
    require("config.theme-mode").apply()
  end,
})
