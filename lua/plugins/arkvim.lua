local terminal = require("arkvim.terminal")
local cava = require("arkvim.cava-theme").read_cava_colors()

-- 富终端（kitty + 能读到背景色配置）：透明背景 + 自定义配色 + 终端光标色。
-- 非富终端一律走 tokyonight 保底：不透明背景、原厂语法色。
local rich = terminal.rich()

-- 颜色：注释/行号在所有终端生效，其余仅富终端生效
local C = {
  comment = "#aeb6c2", -- 注释：偏灰的浅色，透明/深色背景下清楚，但不抢正文
  constant = "#c2a878", -- 枚举/常量：柔和琥珀，与注释不同色
  cursorline = "#1f2335", -- 行高亮：浅淡，不压暗语法
  ghost = "#8a94a8", -- 补全幽灵文本：淡灰（参考注释色深），能看清又不与已输入内容混淆
  linenr = "#b8c0cc", -- 行号：偏灰的浅色，比正文白暗，数字+j/k 跳转时清楚
  unused = "#96a1b8", -- 未使用的 import/include：比注释更冷、更暗一点，但仍可读
}

return {
  {
    "folke/tokyonight.nvim",
    opts = {
      style = "night",
      transparent = rich,
      styles = rich and { sidebars = "transparent", floats = "transparent" } or { sidebars = "dark", floats = "dark" },
      on_colors = function(colors)
        if rich and cava then
          -- cava 渐变里可能有很暗的颜色（如 #233954），直接当语法前景会看不清。
          -- 只取亮度足够的颜色作为强调色，其余保留 tokyonight 原色。
          local function luminance(hex)
            local r = tonumber(hex:sub(2, 3), 16) or 0
            local g = tonumber(hex:sub(4, 5), 16) or 0
            local b = tonumber(hex:sub(6, 7), 16) or 0
            return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255
          end
          local bright = {}
          for _, c in ipairs(cava) do
            if type(c) == "string" and #c == 7 and luminance(c) >= 0.5 then
              bright[#bright + 1] = c
            end
          end
          colors.cyan = bright[1] or colors.cyan
          colors.blue = bright[2] or colors.blue
          colors.purple = bright[3] or colors.purple
          if bright[4] then
            colors.red = bright[4]
          end
          if bright[5] then
            colors.orange = bright[5]
          end
        end
        if rich then
          colors.bg = "NONE"
          colors.bg_dark = "NONE"
          colors.bg_sidebar = "NONE"
          colors.bg_statusline = "NONE"
        end
      end,
      on_highlights = function(hl)
        -- 行号：相对行号（数字 + j/k 跳转）要能快速扫读
        hl.LineNr = { fg = C.linenr }
        hl.LineNrAbove = { fg = C.linenr }
        hl.LineNrBelow = { fg = C.linenr }
        -- 注释：所有终端都统一成可读的浅灰（非富终端也不再用 tokyonight 的深灰）
        hl.Comment = { fg = C.comment }
        -- 未使用的 import/include：保留“被弱化”的语义，但不再黑到看不清
        hl.DiagnosticUnnecessary = { fg = C.unused }

        if not rich then
          return
        end

        -- 语法色：枚举/常量改成不同颜色，且都不太鲜艳
        hl.Constant = { fg = C.constant }
        hl["@constant"] = { fg = C.constant }
        hl["@constant.builtin"] = { fg = C.constant }

        -- 行高亮：编辑区 + 文件树，浅淡不抢眼
        hl.CursorLine = { bg = C.cursorline }
        hl.CursorColumn = { bg = "NONE" }
        hl.SnacksPickerListCursorLine = { bg = C.cursorline }
        hl.SnacksPickerCursorLine = { bg = C.cursorline }
        hl.SnacksPickerBoxCursorLine = { bg = C.cursorline }
        hl.SnacksPickerInputCursorLine = { bg = C.cursorline }
        hl.SnacksPickerPreviewCursorLine = { bg = C.cursorline }

        -- 光标颜色（与 kitty cursor / 拖影 cursor_color 保持一致）
        hl.Cursor = { fg = terminal.cursor_text_color, bg = terminal.cursor_color }

        -- 补全菜单：菜单底 + 选中项要清晰可辨
        hl.Pmenu = { fg = "#c0caf5", bg = "#16161e" }
        hl.PmenuSel = { fg = "#c0caf5", bg = "#2f3d5e", bold = true }
        hl.PmenuSbar = { bg = "#16161e" }
        hl.PmenuThumb = { bg = "#2f3d5e" }
        -- 补全幽灵文本（blink.cmp）：淡灰，能看清又不与已输入内容混淆
        hl.BlinkCmpGhostText = { fg = C.ghost }

        -- 透明背景
        hl.Normal = { bg = "NONE", ctermbg = "NONE" }
        hl.NormalNC = { bg = "NONE", ctermbg = "NONE" }
        hl.NormalFloat = { bg = "NONE", ctermbg = "NONE" }
        hl.TabLine = { bg = "NONE", ctermbg = "NONE" }
        hl.TabLineFill = { bg = "NONE", ctermbg = "NONE" }
        hl.TabLineSel = { bg = "NONE", ctermbg = "NONE" }
      end,
    },
  },
  {
    "folke/snacks.nvim",
    opts = function(_, opts)
      -- 启动页艺术字：Unix 用 bash 脚本（可读 cava 配色），Windows 用 PowerShell 版
      local is_win = vim.fn.has("win32") == 1
      local header_cmd
      if is_win then
        header_cmd = {
          "powershell",
          "-NoProfile",
          "-ExecutionPolicy",
          "Bypass",
          "-File",
          vim.fn.stdpath("config") .. "/lua/arkvim/header.ps1",
        }
      else
        header_cmd = vim.fn.stdpath("config") .. "/lua/arkvim/header.sh"
      end

      opts.image = vim.tbl_deep_extend("force", opts.image or {}, {
        enabled = true,
        -- 初始关闭；LaTeX 普通模式由 arkvim.latex_math_render 动态开启，插入模式关闭
        math = { enabled = false },
      })
      opts.dashboard = vim.tbl_deep_extend("force", opts.dashboard or {}, {
        sections = {
          {
            section = "terminal",
            cmd = header_cmd,
            height = 8,
            padding = 0,
            indent = 0,
            ttl = 0,
          },
          { section = "startup" },
        },
      })
      opts.styles = vim.tbl_deep_extend("force", opts.styles or {}, {
        terminal = {
          wo = { winblend = 0 },
        },
      })
    end,
  },
}
