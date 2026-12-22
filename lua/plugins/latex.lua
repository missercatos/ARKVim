-- LaTeX 支持：texlab LSP + vimtex + treesitter + latexindent + 自定义编译
return {
  -- 语法高亮 / 折叠 / 结构化编辑
  {
    "nvim-treesitter/nvim-treesitter",
    opts = function(_, opts)
      vim.list_extend(opts.ensure_installed, { "latex", "bibtex" })
      -- LaTeX 高亮交给 VimTeX（语法、折叠、conceal、数学文本对象），
      -- 避免 Treesitter 高亮与 vimtex_syntax_enabled 冲突；保留解析器供其他查询使用。
      opts.highlight = opts.highlight or {}
      opts.highlight.disable = opts.highlight.disable or {}
      vim.list_extend(opts.highlight.disable, { "latex" })
    end,
  },

  -- texlab（LSP：补全、诊断、跳转、引用/标签提示）
  {
    "mason-org/mason.nvim",
    optional = true,
    opts = function(_, opts)
      vim.list_extend(opts.ensure_installed, { "texlab" })
    end,
  },
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        texlab = {
          settings = {
            texlab = {
              -- 编译由 arkvim.latex 负责，避免 texlab 在保存时再编译一次
              build = { onSave = false },
              chktex = { onOpenAndSave = false },
              latexFormatter = "latexindent",
              completion = {
                -- 默认 fuzzy 会把大量无关内置命令排进前 50 个结果，导致宏包/自定义命令找不到；
                -- 改成前缀匹配后 \binom、\tikz、\uline、\reduline 等都能正常被补全。
                matcher = "prefix-ignore-case",
              },
            },
          },
        },
      },
    },
  },

  -- vimtex：TOC、标签、引用、命令补全、错误列表等 IDE 功能
  {
    "lervag/vimtex",
    ft = { "tex", "plaintex" },
    init = function()
      vim.g.vimtex_compiler_method = "latexmk"
      vim.g.vimtex_compiler_latexmk = {
        executable = "latexmk",
        options = { "-xelatex", "-synctex=1", "-interaction=nonstopmode", "-file-line-error" },
        continuous = 0,
        callback = 0,
      }
      -- 由 arkvim.latex_preview 负责内嵌预览，禁用 vimtex 自带的外部查看器
      vim.g.vimtex_view_enabled = 0
      vim.g.vimtex_complete_enabled = 1
      vim.g.vimtex_syntax_enabled = 1
      vim.g.vimtex_indent_enabled = 1
      vim.g.vimtex_fold_enabled = 1
      vim.g.vimtex_quickfix_mode = 0
    end,
  },

  -- latexindent：普通 :w 不自动格式化，仅保存退出（:wq/:x/ZZ）或手动 <leader>cf 格式化
  {
    "stevearc/conform.nvim",
    optional = true,
    opts = {
      formatters_by_ft = {
        tex = { "latexindent" },
      },
    },
  },
}
