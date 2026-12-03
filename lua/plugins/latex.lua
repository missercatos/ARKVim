-- LaTeX 支持：texlab LSP + vimtex + treesitter + latexindent + 自定义编译
return {
  -- 语法高亮 / 折叠 / 结构化编辑
  {
    "nvim-treesitter/nvim-treesitter",
    opts = function(_, opts)
      vim.list_extend(opts.ensure_installed, { "latex", "bibtex" })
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
      vim.g.vimtex_view_method = "general"
      vim.g.vimtex_view_general_viewer = "firefox"
      vim.g.vimtex_view_general_options = "--new-tab @pdf"
      vim.g.vimtex_complete_enabled = 1
      vim.g.vimtex_syntax_enabled = 1
      vim.g.vimtex_indent_enabled = 1
      vim.g.vimtex_fold_enabled = 1
      vim.g.vimtex_quickfix_mode = 0
    end,
  },

  -- 保存时用 latexindent 格式化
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
