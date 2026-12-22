-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- 用户可调的基础选项统一放在 ~/.config/nvim/settings.lua。

local editor = require("arkvim.settings").get().editor or {}

-- leader 必须在键位创建前设置
vim.g.mapleader = type(editor.leader) == "string" and editor.leader or " "

if vim.env.DISPLAY == nil and vim.env.WAYLAND_DISPLAY == nil then
  vim.o.termguicolors = false
end

if editor.expandtab ~= nil then
  vim.opt.expandtab = editor.expandtab
end
vim.opt.tabstop = tonumber(editor.tabstop) or 2
vim.opt.shiftwidth = tonumber(editor.shiftwidth) or 2
if editor.number ~= nil then
  vim.opt.number = editor.number
end
if editor.relativenumber ~= nil then
  vim.opt.relativenumber = editor.relativenumber
end
if editor.wrap ~= nil then
  vim.opt.wrap = editor.wrap
end
vim.opt.scrolloff = tonumber(editor.scrolloff) or 4
vim.opt.timeoutlen = tonumber(editor.timeoutlen) or 300
-- Esc 立刻生效（默认 50ms 会把终端里 bash 的 vi 普通模式切换拖慢半拍）
-- 只影响转义序列/键码的等待，不影响 leader 键的超时（那是 timeoutlen）。
vim.opt.ttimeoutlen = tonumber(editor.ttimeoutlen) or 10

-- 真实光标闪烁（配对括号的标记保持常亮，见 arkvim/bracket_cursor.lua）
-- 终端（kitty）还需要 cursor_blink_interval / cursor_stop_blinking_after 配合。
local function cursor_attr(shape)
  if editor.blink_cursor == false then
    return shape
  end
  local on = math.max(0, tonumber(editor.blink_on) or 500)
  local off = math.max(0, tonumber(editor.blink_off) or 500)
  local wait = math.max(on, off)
  return string.format("%s-blinkon%d-blinkoff%d-blinkwait%d", shape, on, off, wait)
end

local BLINK_CURSOR = table.concat({
  "n-v-c-sm:" .. cursor_attr("block"),
  "i-ci-ve:" .. cursor_attr("ver25"),
  "r-cr-o:" .. cursor_attr("hor20"),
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
