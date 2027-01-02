-- 内置浏览器：terminal-browser.nvim（Chromium 通过 Kitty graphics 渲染在 Neovim 分屏里）
-- 冷启动：仅通过命令/快捷键按需加载，不占启动时间。
return {
  {
    "nmannaii/terminal-browser.nvim",
    cmd = { "TerminalBrowser", "TerminalBrowserClose" },
    keys = {
      {
        "<leader>cb",
        function()
          vim.ui.input({ prompt = "浏览器 URL: ", default = "https://" }, function(input)
            if not input or vim.trim(input) == "" then return end
            input = vim.trim(input)
            local ok, tb = pcall(require, "terminal-browser")
            if ok then
              tb.open(input)
            else
              vim.cmd("TerminalBrowser " .. vim.fn.fnameescape(input))
            end
          end)
        end,
        desc = "内置浏览器：打开 URL",
        mode = "n",
      },
      {
        "<leader>cB",
        "<cmd>TerminalBrowserClose<CR>",
        desc = "内置浏览器：关闭",
        mode = "n",
      },
    },
    opts = {
      window = { position = "right", size = 0.45, enter = false },
      max_fps = 30,
      wheel = true,
    },
  },
}
