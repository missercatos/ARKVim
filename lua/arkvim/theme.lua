-- arkvim/theme.lua — 主题色板、配色方案与公共高亮（完全独立于 cava）
--
-- * 色板文件从 ~/.config/nvim/themes/<name> 读取（settings.theme.palette）
-- * 基础配色方案由 settings.theme.colorscheme 决定
-- * 透明背景、光标色、注释/行号等公共高亮在 ColorScheme 后统一应用

local M = {}

local function settings()
  return require("arkvim.settings").get()
end

local function themes_dir()
  return vim.fn.stdpath("config") .. "/themes"
end

local function parse_colors(path)
  local lines = vim.fn.readfile(path)
  local vertical, horizontal = {}, {}
  local foreground
  for _, line in ipairs(lines) do
    local cleaned = line:gsub("^%s*[;#]%s*", "")
    local hidx, hhex = cleaned:match("^%s*horizontal_gradient_color_(%d+)%s*=%s*['\"]?#?([0-9a-fA-F]+)")
    if hidx then
      horizontal[#horizontal + 1] = "#" .. hhex
    else
      local idx, hex = cleaned:match("^%s*gradient_color_(%d+)%s*=%s*['\"]?#?([0-9a-fA-F]+)")
      if idx then
        vertical[#vertical + 1] = "#" .. hex
      end
    end
    local fg = cleaned:match("^%s*foreground%s*=%s*['\"]?#?([0-9a-fA-F]+)")
    if fg then
      foreground = "#" .. fg
    end
  end
  if #vertical > 0 then
    return vertical
  end
  if #horizontal > 0 then
    return horizontal
  end
  if foreground then
    return { foreground }
  end
  return nil
end

---@param name? string|false
---@return string?
function M.palette_path(name)
  if type(name) ~= "string" or name == "" then
    return nil
  end
  local path = themes_dir() .. "/" .. name
  if vim.fn.filereadable(path) == 1 then
    return path
  end
  return nil
end

--- 读取色板的原始颜色列表
---@param name? string|false
---@return string[]?
function M.read_palette(name)
  local path = M.palette_path(name)
  if not path then
    return nil
  end
  local ok, colors = pcall(parse_colors, path)
  if ok and colors and #colors > 0 then
    return colors
  end
  return nil
end

--- 提取亮度足够的强调色（用于 tokyonight 的 cyan/blue/purple/red/orange）
---@param name? string|false
---@return string[]?
function M.bright_colors(name)
  local colors = M.read_palette(name)
  if not colors then
    return nil
  end
  local function luminance(hex)
    local r = tonumber(hex:sub(2, 3), 16) or 0
    local g = tonumber(hex:sub(4, 5), 16) or 0
    local b = tonumber(hex:sub(6, 7), 16) or 0
    return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255
  end
  local bright = {}
  for _, c in ipairs(colors) do
    if type(c) == "string" and #c == 7 and luminance(c) >= 0.5 then
      bright[#bright + 1] = c
    end
  end
  return #bright > 0 and bright or nil
end

local function normalize_hex(value)
  if type(value) ~= "string" then
    return nil
  end
  local c = vim.trim(value):gsub("^#", "")
  if #c == 3 then
    c = c:sub(1, 1):rep(2) .. c:sub(2, 2):rep(2) .. c:sub(3, 3):rep(2)
  end
  if #c == 6 and c:match("^[0-9a-fA-F]+$") then
    return "#" .. c:lower()
  end
  return nil
end

local KNOWN_BACKGROUNDS = {
  ["black"] = "#000000",
  ["catppuccin"] = "#1e1e2e",
  ["catppuccin-mocha"] = "#1e1e2e",
  ["catppuccin-macchiato"] = "#24273a",
  ["catppuccin-frappe"] = "#303446",
  ["catppuccin-latte"] = "#eff1f5",
  ["tokyonight-night"] = "#1a1b26",
  ["tokyonight-storm"] = "#24283b",
  ["tokyonight-moon"] = "#222436",
  ["tokyonight-day"] = "#e1e2e7",
  ["nord"] = "#2e3440",
  ["solarized"] = "#002b36",
}

local function palette_background(name)
  local path = M.palette_path(name)
  if not path then
    return nil
  end
  local ok, lines = pcall(vim.fn.readfile, path)
  if not ok then
    return nil
  end
  for _, line in ipairs(lines) do
    local hex = line:match("^%s*background%s*=%s*['\"]?#([0-9a-fA-F]+)['\"]?")
    if hex then
      return normalize_hex(hex)
    end
  end
  return nil
end

--- 不透明模式下的背景色
--- 支持 "#rrggbb" / 主题色板名（mocha、tokyonight…）/ 常见配色方案名
---@return string
function M.background_color()
  local cfg = settings().theme or {}
  local raw = cfg.background
  if raw == nil or raw == "" then
    return "#000000"
  end
  if type(raw) ~= "string" then
    return "#000000"
  end
  local value = vim.trim(raw)
  local direct = normalize_hex(value)
  if direct then
    return direct
  end
  local key = value:lower()
  return palette_background(key) or KNOWN_BACKGROUNDS[key] or "#000000"
end

--- 是否启用透明背景（"auto" 跟随终端能力探测）
---@return boolean
function M.transparent()
  local cfg = settings().theme or {}
  local value = cfg.transparent
  if value == nil or value == "auto" then
    return require("arkvim.terminal").rich()
  end
  return value == true
end

--- 当前主题是否使用富终端自定义配色（非富终端保留原厂语法色）
---@return boolean
function M.rich()
  return require("arkvim.terminal").rich()
end

--- 在 colorscheme 加载后统一应用用户自定义高亮
function M.apply_highlights()
  local cfg = settings().theme or {}
  local C = cfg.colors or {}
  local terminal = require("arkvim.terminal")
  local rich = terminal.rich()
  local transparent = M.transparent()
  local phosphor = cfg.colorscheme == "phosphor"

  local function set(name, value)
    if type(value) == "table" and next(value) then
      vim.api.nvim_set_hl(0, name, value)
    end
  end

  local function set_bg(name, bg)
    local current = vim.api.nvim_get_hl(0, { name = name, link = false })
    current.bg = bg
    if bg == "NONE" then
      current.ctermbg = "NONE"
    end
    vim.api.nvim_set_hl(0, name, current)
  end

  if not phosphor then
    if type(C.linenr) == "string" then
      set("LineNr", { fg = C.linenr })
      set("LineNrAbove", { fg = C.linenr })
      set("LineNrBelow", { fg = C.linenr })
    end
    if type(C.comment) == "string" then
      set("Comment", { fg = C.comment })
    end
    if type(C.unused) == "string" then
      set("DiagnosticUnnecessary", { fg = C.unused })
    end
  end

  if rich then
    -- 光标颜色（与 kitty cursor / 拖影 cursor_color 保持一致）
    set("Cursor", { fg = terminal.cursor_text_color, bg = terminal.cursor_color })

    if not phosphor then
      if type(C.constant) == "string" then
        set("Constant", { fg = C.constant })
        set("@constant", { fg = C.constant })
        set("@constant.builtin", { fg = C.constant })
      end

      if type(C.cursorline) == "string" then
        set("CursorLine", { bg = C.cursorline })
        set("CursorColumn", { bg = "NONE" })
        set("SnacksPickerListCursorLine", { bg = C.cursorline })
        set("SnacksPickerCursorLine", { bg = C.cursorline })
        set("SnacksPickerBoxCursorLine", { bg = C.cursorline })
        set("SnacksPickerInputCursorLine", { bg = C.cursorline })
        set("SnacksPickerPreviewCursorLine", { bg = C.cursorline })
      end

      -- 启动页 footer / 闪电图标：使用主题淡蓝色
      set("SnacksDashboardFooter", { fg = "#7aa2f7" })

      -- 补全菜单：菜单底 + 选中项要清晰可辨
      set("Pmenu", { fg = "#c0caf5", bg = "#16161e" })
      set("PmenuSel", { fg = "#c0caf5", bg = "#2f3d5e", bold = true })
      set("PmenuSbar", { bg = "#16161e" })
      set("PmenuThumb", { bg = "#2f3d5e" })
      if type(C.ghost) == "string" then
        set("BlinkCmpGhostText", { fg = C.ghost })
      end
    end
  end

  if transparent then
    set_bg("Normal", "NONE")
    set_bg("NormalNC", "NONE")
    set_bg("NormalFloat", "NONE")
    set_bg("TabLine", "NONE")
    set_bg("TabLineFill", "NONE")
    set_bg("TabLineSel", "NONE")
  else
    local bg = M.background_color()
    set_bg("Normal", bg)
    set_bg("NormalNC", bg)
    set_bg("NormalFloat", bg)
  end
end

--- 按 settings.theme.colorscheme 应用配色方案
function M.apply_colorscheme()
  local cfg = settings().theme or {}
  local scheme = cfg.colorscheme
  if type(scheme) ~= "string" or scheme == "" then
    scheme = "tokyonight-night"
  end
  if vim.g.colors_name == scheme then
    M.apply_highlights()
    return
  end
  local ok = pcall(vim.cmd.colorscheme, scheme)
  if not ok then
    pcall(vim.cmd.colorscheme, "tokyonight-night")
  end
end

--- 注册 ColorScheme 自动高亮（需在 colorscheme 首次加载前调用一次）
function M.setup()
  local grp = vim.api.nvim_create_augroup("arkvim_theme", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = grp,
    callback = function()
      M.apply_highlights()
    end,
  })
end

return M
