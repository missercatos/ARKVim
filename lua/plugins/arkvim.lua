-- ARKVIM 主题 / 启动页 / 图像设置
-- 主题色板来自 ~/.config/nvim/themes/<name>，由 config.lua 选择，
-- 不再读取 ~/.config/cava。
local terminal = require("arkvim.terminal")
local theme = require("arkvim.theme")
local settings = require("arkvim.settings").get()
local theme_cfg = settings.theme or {}

theme.setup()

local rich = terminal.rich()
local transparent = theme.transparent()
local bright = theme.bright_colors(theme_cfg.palette)

local scheme = tostring(theme_cfg.colorscheme or "tokyonight-night")
local style = scheme:match("^tokyonight%-(.+)$") or "night"
if not ({ night = true, storm = true, moon = true, day = true })[style] then
  style = "night"
end

return {
  {
    "folke/tokyonight.nvim",
    opts = {
      style = style,
      transparent = transparent,
      styles = transparent and { sidebars = "transparent", floats = "transparent" }
        or { sidebars = "dark", floats = "dark" },
      on_colors = function(colors)
        if rich and bright then
          -- 色板里可能有很暗的颜色（如 #233954），直接当语法前景会看不清。
          -- 只取亮度足够的颜色作为强调色，其余保留 tokyonight 原色。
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
        if transparent then
          colors.bg = "NONE"
          colors.bg_dark = "NONE"
          colors.bg_sidebar = "NONE"
          colors.bg_statusline = "NONE"
        else
          colors.bg = theme.background_color()
        end
      end,
    },
  },
  {
    "folke/snacks.nvim",
    opts = function(_, opts)
      -- 启动页艺术字：用 settings.theme.palette 对应的色板渲染
      local is_win = vim.fn.has("win32") == 1
      local script = is_win and (vim.fn.stdpath("config") .. "/lua/arkvim/header.ps1")
        or (vim.fn.stdpath("config") .. "/lua/arkvim/header.sh")
      local palette_path = theme.palette_path(theme_cfg.palette) or ""
      local header_cmd
      if is_win then
        header_cmd = {
          "powershell",
          "-NoProfile",
          "-ExecutionPolicy",
          "Bypass",
          "-File",
          script,
          palette_path,
        }
      else
        header_cmd = { script, palette_path }
      end

      opts.image = vim.tbl_deep_extend("force", opts.image or {}, {
        enabled = true,
        -- 普通模式和插入模式都不渲染数学公式，保持 LaTeX 源码可编辑
        math = { enabled = false },
        -- 视频交给外部 mpv，不要被 static image viewer 接管
        formats = { "png", "jpg", "jpeg", "gif", "bmp", "webp", "tiff", "heic", "avif", "pdf", "icns" },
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
          { section = "startup", icon = " " },
        },
      })
      opts.styles = vim.tbl_deep_extend("force", opts.styles or {}, {
        terminal = {
          wo = { winblend = 0 },
        },
      })

      -- 启动页底部统计文案：Neovim loaded → arkvim loaded
      local ok_dash, dashboard = pcall(require, "snacks.dashboard")
      if ok_dash and dashboard and dashboard.sections then
        dashboard.sections.startup = function(item)
          item = item or {}
          local stats = dashboard.lazy_stats and dashboard.lazy_stats.startuptime > 0
              and dashboard.lazy_stats
            or require("lazy.stats").stats()
          dashboard.lazy_stats = stats
          local ms = (math.floor(stats.startuptime * 100 + 0.5) / 100)
          local icon = item.icon or "⚡ "
          return {
            align = "center",
            text = {
              { icon .. "arkvim loaded ", hl = "footer" },
              { stats.loaded .. "/" .. stats.count, hl = "special" },
              { " plugins in ", hl = "footer" },
              { ms .. "ms", hl = "special" },
            },
          }
        end
      end
    end,
  },
}
