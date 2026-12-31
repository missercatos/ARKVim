-- arkvim/leetcode_logo.lua — LeetCode 菜单页的像素风 LEETCODE 标题
--
-- 替换 leetcode.nvim 自带的单色 ASCII 菜单头：
--   * 像素字形 + 一层浅色描边，类似 ARKVIM 启动页的描边艺术字
--   * 用半块字符（▀ / ▄）在终端里画出接近正方形的像素
--   * 横向渐变颜色来自当前主题色板（themes/<palette>），并随 ColorScheme 刷新

local M = {}

local api = vim.api

local WORD = "LEETCODE"

-- 每个字形 7 列 x 13 行像素，'#' 为填充像素，'.' 为空
local GLYPH_W = 7
local GLYPH_H = 13
local GLYPH_PITCH = 10 -- 字形宽 7 + 左右描边各 1 + 字间空隙 1

local FONT = {
  L = {
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "#######",
    "#######",
  },
  E = {
    "#######",
    "#######",
    "##.....",
    "##.....",
    "##.....",
    "#####..",
    "#####..",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "#######",
    "#######",
  },
  T = {
    "#######",
    "#######",
    "..###..",
    "..###..",
    "..###..",
    "..###..",
    "..###..",
    "..###..",
    "..###..",
    "..###..",
    "..###..",
    "..###..",
    "..###..",
  },
  C = {
    ".#####.",
    "#######",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "##.....",
    "#######",
    ".#####.",
  },
  O = {
    ".#####.",
    "#######",
    "##...##",
    "##...##",
    "##...##",
    "##...##",
    "##...##",
    "##...##",
    "##...##",
    "##...##",
    "##...##",
    "#######",
    ".#####.",
  },
  D = {
    "######.",
    "#######",
    "##...##",
    "##...##",
    "##...##",
    "##...##",
    "##...##",
    "##...##",
    "##...##",
    "##...##",
    "##...##",
    "#######",
    "######.",
  },
}

-- 像素类型：0 空，1 主体填充，2 外描边
local EMPTY, FILL, OUTLINE = 0, 1, 2

local FALLBACK_COLORS = {
  "#7dcfff",
  "#7aa2f7",
  "#bb9af7",
  "#f7768e",
  "#ff9e64",
}

local function build_pixel_grid()
  local glyph_count = #WORD
  local width = GLYPH_PITCH * (glyph_count - 1) + (GLYPH_W + 2)
  local height = GLYPH_H + 2

  local fill = {}
  for y = 1, height do
    fill[y] = {}
    for x = 1, width do
      fill[y][x] = false
    end
  end

  for i = 1, glyph_count do
    local char = WORD:sub(i, i)
    local glyph = FONT[char]
    if glyph then
      local base = (i - 1) * GLYPH_PITCH
      for gy = 1, GLYPH_H do
        local row = glyph[gy]
        for gx = 1, GLYPH_W do
          if row:sub(gx, gx) == "#" then
            fill[gy + 1][base + gx + 1] = true
          end
        end
      end
    end
  end

  -- 生成主体 + 8 邻域 1px 描边
  local grid = {}
  for y = 1, height do
    grid[y] = {}
    for x = 1, width do
      if fill[y][x] then
        grid[y][x] = FILL
      else
        local near = false
        for dy = -1, 1 do
          for dx = -1, 1 do
            local yy, xx = y + dy, x + dx
            if fill[yy] and fill[yy][xx] then
              near = true
              break
            end
          end
          if near then
            break
          end
        end
        grid[y][x] = near and OUTLINE or EMPTY
      end
    end
  end

  return grid, width, height
end

local PIXELS, LOGO_W, LOGO_H = build_pixel_grid()

local function parse_hex(hex)
  if type(hex) ~= "string" then
    return nil
  end
  local s = hex:gsub("^#", "")
  if #s ~= 6 then
    return nil
  end
  local r = tonumber(s:sub(1, 2), 16)
  local g = tonumber(s:sub(3, 4), 16)
  local b = tonumber(s:sub(5, 6), 16)
  if not r or not g or not b then
    return nil
  end
  return r, g, b
end

local function to_hex(r, g, b)
  local function clamp(v)
    return math.max(0, math.min(255, math.floor(v + 0.5)))
  end
  return string.format("#%02x%02x%02x", clamp(r), clamp(g), clamp(b))
end

local function palette_colors()
  local ok_theme, theme = pcall(require, "arkvim.theme")
  local ok_settings, settings = pcall(require, "arkvim.settings")
  local name
  if ok_settings then
    local cfg = settings.get()
    name = cfg and cfg.theme and cfg.theme.palette
  end
  if ok_theme then
    local colors = theme.read_palette(name)
    if colors and #colors > 0 then
      return colors
    end
  end
  return FALLBACK_COLORS
end

local function make_gradient(colors)
  local rgb = {}
  for _, hex in ipairs(colors) do
    local r, g, b = parse_hex(hex)
    if r then
      rgb[#rgb + 1] = { r, g, b }
    end
  end
  if #rgb == 0 then
    for _, hex in ipairs(FALLBACK_COLORS) do
      local r, g, b = parse_hex(hex)
      rgb[#rgb + 1] = { r, g, b }
    end
  end

  local seg = math.max(#rgb - 1, 1)
  return function(t)
    if #rgb == 1 then
      local c = rgb[1]
      return to_hex(c[1], c[2], c[3])
    end
    local pos = math.max(0, math.min(1, t)) * seg
    local idx = math.min(math.floor(pos), seg - 1) + 1
    local f = pos - (idx - 1)
    if idx >= #rgb then
      idx = #rgb - 1
      f = 1
    end
    local a, b = rgb[idx], rgb[idx + 1]
    return to_hex(a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f, a[3] + (b[3] - a[3]) * f)
  end
end

local function lighten(hex, amount)
  local r, g, b = parse_hex(hex)
  if not r then
    return hex
  end
  return to_hex(r + (255 - r) * amount, g + (255 - g) * amount, b + (255 - b) * amount)
end

-- 记录所有用到的组合高亮，刷新主题时重设颜色
local style_groups = {}
local header_installed = false

local function style_name(x, top_type, bot_type)
  return ("ArkLeetLogo_%d_%d_%d"):format(x, top_type, bot_type)
end

local function refresh_highlights()
  local gradient = make_gradient(palette_colors())

  local function pixel_color(x, kind)
    local base = gradient(x / (LOGO_W - 1))
    if kind == OUTLINE then
      return lighten(base, 0.45)
    end
    return base
  end

  for name, meta in pairs(style_groups) do
    local top = meta.top
    local bot = meta.bot
    local fg_kind = top ~= EMPTY and top or bot
    local hl = { fg = pixel_color(meta.x, fg_kind) }
    if top ~= EMPTY and bot ~= EMPTY then
      hl.bg = pixel_color(meta.x, bot)
    end
    api.nvim_set_hl(0, name, hl)
  end
end

local function build_header()
  local Lines = require("leetcode-ui.lines")
  local Header = Lines:extend("ArkLeetMenuHeader")

  function Header:init()
    Header.super.init(self, {}, {})

    -- 每两个像素行合成一个终端行
    local rows = math.ceil(LOGO_H / 2)
    for row = 1, rows do
      local y_top = row * 2 - 1
      local y_bot = row * 2

      local run_text, run_hl = "", nil
      local function flush()
        if run_text ~= "" then
          self:append(run_text, run_hl)
          run_text, run_hl = "", nil
        end
      end

      for x = 1, LOGO_W do
        local top = PIXELS[y_top] and PIXELS[y_top][x] or EMPTY
        local bot = PIXELS[y_bot] and PIXELS[y_bot][x] or EMPTY

        local char, hl
        if top == EMPTY and bot == EMPTY then
          char, hl = " ", nil
        elseif top ~= EMPTY and bot ~= EMPTY then
          char = "▀"
          hl = style_name(x, top, bot)
          if not style_groups[hl] then
            style_groups[hl] = { x = x, top = top, bot = bot }
          end
        elseif top ~= EMPTY then
          char = "▀"
          hl = style_name(x, top, EMPTY)
          if not style_groups[hl] then
            style_groups[hl] = { x = x, top = top, bot = EMPTY }
          end
        else
          char = "▄"
          hl = style_name(x, EMPTY, bot)
          if not style_groups[hl] then
            style_groups[hl] = { x = x, top = EMPTY, bot = bot }
          end
        end

        if hl == run_hl then
          run_text = run_text .. char
        else
          flush()
          run_text, run_hl = char, hl
        end
      end
      flush()
      self:endl()
    end
  end

  return Header()
end

--- 用自定义标题替换 leetcode.nvim 的菜单头（在 leetcode.setup 前调用）
function M.install()
  local ok = pcall(function()
    local header = build_header()
    package.loaded["leetcode-ui.lines.menu-header"] = header
  end)
  if not ok then
    return
  end

  local first_time = not header_installed
  header_installed = true

  refresh_highlights()
  if first_time then
    local grp = api.nvim_create_augroup("arkvim_leetcode_logo", { clear = true })
    api.nvim_create_autocmd("ColorScheme", {
      group = grp,
      callback = function()
        refresh_highlights()
      end,
    })
  end
end

return M
