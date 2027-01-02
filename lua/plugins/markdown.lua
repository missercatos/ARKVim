return {
  -- render-markdown: in-buffer markdown rendering (lazy: only on markdown buffers)
  {
    "MeanderingProgrammer/render-markdown.nvim",
    ft = { "markdown", "codecompanion" },
    opts = {
      enabled = true,
      -- 普通模式/命令行/终端渲染；插入模式不渲染（另有 InsertEnter 自动关闭兜底）
      render_modes = { "n", "c", "t" },
      file_types = { "markdown", "codecompanion" },
      heading = { enabled = true },
      code = { enabled = true },
      dash = { enabled = true },
      bullet = { enabled = true },
      link = { enabled = true },
      quote = { enabled = true },
      sign = { enabled = false },
    },
  },

  -- markdown-preview.nvim: 预览优先交给内置浏览器 terminal-browser.nvim
  {
    "iamcco/markdown-preview.nvim",
    ft = "markdown",
    dependencies = { "nmannaii/terminal-browser.nvim" },
    build = function() vim.fn["mkdp#util#install"]() end,
    keys = {
      {
        "<leader>cp",
        ft = "markdown",
        function()
          local ok, integ = pcall(require, "terminal-browser.integrations.markdown_preview")
          if ok then
            integ.toggle()
          else
            vim.cmd("MarkdownPreviewToggle")
          end
        end,
        desc = "Markdown Preview (内置浏览器)",
      },
    },
    config = function()
      vim.g.mkdp_auto_start = false
      vim.g.mkdp_auto_close = true
      vim.g.mkdp_refresh_slow = false
      vim.g.mkdp_browser = ""
      local ok, integ = pcall(require, "terminal-browser.integrations.markdown_preview")
      if ok and vim.fn.executable("terminal-browser") == 1 then
        pcall(integ.setup)
      end
    end,
  },

  -- img-clip: paste image from clipboard to markdown
  {
    "HakonHarnes/img-clip.nvim",
    ft = { "markdown", "tex", "html", "rst" },
    keys = {
      { "<leader>pi", function() require("img-clip").pasteImage() end, desc = "Paste image" },
    },
    opts = {
      default = {
        dir_path = "assets",
        file_name = "%Y-%m-%d-%H-%M-%S",
        url_path = "assets/",
        use_absolute_path = false,
        relative_to_current_file = true,
      },
    },
  },
}
