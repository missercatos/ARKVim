-- Phosphor: 荧光纯绿色电子/CRT 风格配色
-- 在 settings.lua 中设置 colorscheme = "phosphor"（可配合 palette = "phosphor"）

vim.cmd("hi clear")
if vim.fn.exists("syntax_on") == 1 then
  vim.cmd("syntax reset")
end
vim.o.background = "dark"
vim.g.colors_name = "phosphor"

local C = {
  bg = "#000000",
  bg_alt = "#001400",
  bg_soft = "#002400",
  bg_sel = "#004d1a",
  bg_cursor = "#003300",
  fg = "#00ff00",
  fg_bright = "#b6ffb6",
  fg_mid = "#66ff99",
  fg_dim = "#00b33c",
  fg_dark = "#007a1f",
  accent = "#39ff14",
}

local function hi(name, opts)
  vim.api.nvim_set_hl(0, name, opts)
end

-- UI
hi("Normal", { fg = C.fg, bg = C.bg })
hi("NormalNC", { fg = C.fg, bg = C.bg })
hi("NormalFloat", { fg = C.fg, bg = C.bg_alt })
hi("FloatBorder", { fg = C.fg_dim, bg = C.bg_alt })
hi("FloatTitle", { fg = C.fg_bright, bg = C.bg_alt, bold = true })
hi("EndOfBuffer", { fg = C.bg })
hi("Cursor", { fg = C.bg, bg = C.fg })
hi("TermCursor", { fg = C.bg, bg = C.fg })
hi("CursorLine", { bg = C.bg_cursor })
hi("CursorColumn", { bg = C.bg_cursor })
hi("ColorColumn", { bg = C.bg_alt })
hi("LineNr", { fg = C.fg_dark })
hi("LineNrAbove", { fg = C.fg_dark })
hi("LineNrBelow", { fg = C.fg_dark })
hi("CursorLineNr", { fg = C.fg, bold = true })
hi("CursorLineSign", { fg = C.fg })
hi("SignColumn", { fg = C.fg_dim, bg = C.bg })
hi("FoldColumn", { fg = C.fg_dark, bg = C.bg })
hi("Folded", { fg = C.fg_dim, bg = C.bg_soft })
hi("Visual", { bg = C.bg_sel })
hi("VisualNOS", { bg = C.bg_sel })
hi("Search", { fg = C.bg, bg = C.fg, bold = true })
hi("IncSearch", { fg = C.bg, bg = C.fg_mid, bold = true })
hi("CurSearch", { fg = C.bg, bg = C.fg_bright, bold = true })
hi("MatchParen", { fg = C.bg, bg = C.fg, bold = true })
hi("NonText", { fg = C.fg_dark })
hi("SpecialKey", { fg = C.fg_dark })
hi("Whitespace", { fg = C.fg_dark })
hi("Conceal", { fg = C.fg_dark })
hi("Directory", { fg = C.fg_mid })
hi("Title", { fg = C.fg_bright, bold = true })
hi("Question", { fg = C.fg_mid })
hi("MoreMsg", { fg = C.fg_mid })
hi("ModeMsg", { fg = C.fg, bold = true })
hi("ErrorMsg", { fg = C.bg, bg = C.fg_bright, bold = true })
hi("WarningMsg", { fg = C.fg_bright, bold = true })
hi("Error", { fg = C.bg, bg = C.fg_bright })
hi("Todo", { fg = C.bg, bg = C.fg_mid, bold = true })

-- Status / tabs
hi("StatusLine", { fg = C.fg, bg = C.bg_alt })
hi("StatusLineNC", { fg = C.fg_dim, bg = C.bg_alt })
hi("TabLine", { fg = C.fg_dim, bg = C.bg })
hi("TabLineFill", { fg = C.fg_dark, bg = C.bg })
hi("TabLineSel", { fg = C.fg, bg = C.bg_sel, bold = true })
hi("WinSeparator", { fg = C.fg_dark, bg = C.bg })
hi("VertSplit", { fg = C.fg_dark, bg = C.bg })

-- Popup / completion
hi("Pmenu", { fg = C.fg, bg = C.bg_alt })
hi("PmenuSel", { fg = C.bg, bg = C.fg, bold = true })
hi("PmenuSbar", { bg = C.bg_soft })
hi("PmenuThumb", { bg = C.fg_dim })
hi("BlinkCmpGhostText", { fg = C.fg_dark, italic = true })
hi("BlinkCmpMenuBorder", { fg = C.fg_dim, bg = C.bg_alt })
hi("BlinkCmpDocBorder", { fg = C.fg_dim, bg = C.bg_alt })
hi("BlinkCmpSignatureHelpBorder", { fg = C.fg_dim, bg = C.bg_alt })
hi("PmenuBorder", { fg = C.fg_dim, bg = C.bg_alt })

-- Syntax
hi("Comment", { fg = C.fg_dim, italic = true })
hi("SpecialComment", { fg = C.fg_dim, italic = true })
hi("Constant", { fg = C.fg_bright })
hi("String", { fg = C.fg_mid })
hi("Character", { fg = C.fg_mid })
hi("Number", { fg = C.fg_bright })
hi("Boolean", { fg = C.fg_bright, bold = true })
hi("Float", { fg = C.fg_bright })
hi("Identifier", { fg = C.fg })
hi("Function", { fg = C.fg_bright })
hi("Statement", { fg = C.fg, bold = true })
hi("Conditional", { fg = C.fg, bold = true })
hi("Repeat", { fg = C.fg, bold = true })
hi("Label", { fg = C.fg_mid })
hi("Operator", { fg = C.fg_mid })
hi("Keyword", { fg = C.fg, bold = true })
hi("Exception", { fg = C.fg_bright, bold = true })
hi("PreProc", { fg = C.fg_mid })
hi("Include", { fg = C.fg_mid, bold = true })
hi("Define", { fg = C.fg_mid })
hi("Macro", { fg = C.fg_mid })
hi("PreCondit", { fg = C.fg_mid })
hi("Type", { fg = C.fg_mid })
hi("StorageClass", { fg = C.fg, bold = true })
hi("Structure", { fg = C.fg_mid })
hi("Typedef", { fg = C.fg_mid })
hi("Special", { fg = C.fg_bright })
hi("SpecialChar", { fg = C.fg_bright })
hi("Tag", { fg = C.fg_mid })
hi("Delimiter", { fg = C.fg_dim })
hi("Debug", { fg = C.fg_mid })
hi("Underlined", { fg = C.fg_mid, underline = true })

-- Diff / git
hi("DiffAdd", { fg = C.fg, bg = "#003300" })
hi("DiffChange", { fg = C.fg_mid, bg = C.bg_alt })
hi("DiffDelete", { fg = C.fg_dim, bg = C.bg_alt })
hi("DiffText", { fg = C.bg, bg = C.fg_mid, bold = true })
hi("GitSignsAdd", { fg = C.fg, bold = true })
hi("GitSignsChange", { fg = C.fg_mid, bold = true })
hi("GitSignsDelete", { fg = C.fg_dim, bold = true })

-- Diagnostics
hi("DiagnosticError", { fg = C.fg_bright, bold = true })
hi("DiagnosticWarn", { fg = C.fg_mid })
hi("DiagnosticInfo", { fg = C.fg })
hi("DiagnosticHint", { fg = C.fg_dim })
hi("DiagnosticUnnecessary", { fg = C.fg_dark })
hi("DiagnosticUnderlineError", { fg = C.fg_bright, underline = true })
hi("DiagnosticUnderlineWarn", { fg = C.fg_mid, underline = true })
hi("DiagnosticUnderlineInfo", { fg = C.fg, underline = true })
hi("DiagnosticUnderlineHint", { fg = C.fg_dim, underline = true })
hi("DiagnosticSignError", { fg = C.fg_bright, bold = true })
hi("DiagnosticSignWarn", { fg = C.fg_mid, bold = true })
hi("DiagnosticSignInfo", { fg = C.fg, bold = true })
hi("DiagnosticSignHint", { fg = C.fg_dim, bold = true })
hi("DiagnosticVirtualTextError", { fg = C.fg_bright })
hi("DiagnosticVirtualTextWarn", { fg = C.fg_mid })
hi("DiagnosticVirtualTextInfo", { fg = C.fg })
hi("DiagnosticVirtualTextHint", { fg = C.fg_dim })
hi("DiagnosticFloatingError", { fg = C.fg_bright })
hi("DiagnosticFloatingWarn", { fg = C.fg_mid })
hi("DiagnosticFloatingInfo", { fg = C.fg })
hi("DiagnosticFloatingHint", { fg = C.fg_dim })

-- LSP
hi("LspReferenceText", { bg = C.bg_soft })
hi("LspReferenceRead", { bg = C.bg_soft })
hi("LspReferenceWrite", { bg = C.bg_soft, underline = true })
hi("LspInlayHint", { fg = C.fg_dark, italic = true })
hi("LspCodeLens", { fg = C.fg_dark })
hi("LspSignatureActiveParameter", { fg = C.bg, bg = C.fg_mid, bold = true })

-- Treesitter
local ts = {
  ["@comment"] = { fg = C.fg_dim, italic = true },
  ["@comment.documentation"] = { fg = C.fg_dim, italic = true },
  ["@keyword"] = { fg = C.fg, bold = true },
  ["@keyword.function"] = { fg = C.fg, bold = true },
  ["@keyword.operator"] = { fg = C.fg, bold = true },
  ["@keyword.return"] = { fg = C.fg, bold = true },
  ["@conditional"] = { fg = C.fg, bold = true },
  ["@repeat"] = { fg = C.fg, bold = true },
  ["@storageclass"] = { fg = C.fg, bold = true },
  ["@include"] = { fg = C.fg_mid, bold = true },
  ["@exception"] = { fg = C.fg_bright, bold = true },
  ["@operator"] = { fg = C.fg_mid },
  ["@string"] = { fg = C.fg_mid },
  ["@string.escape"] = { fg = C.fg_bright, bold = true },
  ["@character"] = { fg = C.fg_mid },
  ["@constant"] = { fg = C.fg_bright },
  ["@constant.builtin"] = { fg = C.fg_bright, bold = true },
  ["@constant.macro"] = { fg = C.fg_bright },
  ["@number"] = { fg = C.fg_bright },
  ["@boolean"] = { fg = C.fg_bright, bold = true },
  ["@property"] = { fg = C.fg },
  ["@field"] = { fg = C.fg },
  ["@parameter"] = { fg = C.fg },
  ["@variable"] = { fg = C.fg },
  ["@variable.builtin"] = { fg = C.fg_mid, italic = true },
  ["@variable.member"] = { fg = C.fg },
  ["@type"] = { fg = C.fg_mid },
  ["@type.builtin"] = { fg = C.fg_mid, bold = true },
  ["@structure"] = { fg = C.fg_mid },
  ["@namespace"] = { fg = C.fg_mid },
  ["@preproc"] = { fg = C.fg_mid },
  ["@function"] = { fg = C.fg_bright },
  ["@function.call"] = { fg = C.fg_bright },
  ["@function.method"] = { fg = C.fg_bright },
  ["@method"] = { fg = C.fg_bright },
  ["@constructor"] = { fg = C.fg_bright },
  ["@punctuation"] = { fg = C.fg_dim },
  ["@punctuation.bracket"] = { fg = C.fg },
  ["@punctuation.delimiter"] = { fg = C.fg_dim },
  ["@punctuation.special"] = { fg = C.fg_bright },
  ["@label"] = { fg = C.fg_mid },
  ["@attribute"] = { fg = C.fg_mid },
  ["@tag"] = { fg = C.fg_mid },
  ["@tag.attribute"] = { fg = C.fg },
  ["@tag.delimiter"] = { fg = C.fg_dim },
  ["@error"] = { fg = C.bg, bg = C.fg_bright },
}
for name, opts in pairs(ts) do
  hi(name, opts)
end

-- LSP semantic tokens
local lsp = {
  ["@lsp.type.keyword"] = { fg = C.fg, bold = true },
  ["@lsp.type.namespace"] = { fg = C.fg_mid },
  ["@lsp.type.class"] = { fg = C.fg_mid },
  ["@lsp.type.struct"] = { fg = C.fg_mid },
  ["@lsp.type.enum"] = { fg = C.fg_mid },
  ["@lsp.type.interface"] = { fg = C.fg_mid },
  ["@lsp.type.typeParameter"] = { fg = C.fg_mid },
  ["@lsp.type.function"] = { fg = C.fg_bright },
  ["@lsp.type.method"] = { fg = C.fg_bright },
  ["@lsp.type.property"] = { fg = C.fg },
  ["@lsp.type.variable"] = { fg = C.fg },
  ["@lsp.type.parameter"] = { fg = C.fg },
  ["@lsp.type.constant"] = { fg = C.fg_bright },
  ["@lsp.type.number"] = { fg = C.fg_bright },
  ["@lsp.type.comment"] = { fg = C.fg_dim, italic = true },
}
for name, opts in pairs(lsp) do
  hi(name, opts)
end

-- Rainbow delimiters
hi("RainbowDelimiterRed", { fg = C.fg })
hi("RainbowDelimiterYellow", { fg = C.fg_mid })
hi("RainbowDelimiterBlue", { fg = C.fg_bright })
hi("RainbowDelimiterOrange", { fg = C.fg_dim })
hi("RainbowDelimiterGreen", { fg = C.accent })
hi("RainbowDelimiterViolet", { fg = C.fg_mid })
hi("RainbowDelimiterCyan", { fg = C.fg_bright })

-- Snacks dashboard / picker
hi("SnacksDashboardNormal", { fg = C.fg, bg = C.bg })
hi("SnacksDashboardHeader", { fg = C.fg, bold = true })
hi("SnacksDashboardTitle", { fg = C.fg_bright, bold = true })
hi("SnacksDashboardKey", { fg = C.fg, bold = true })
hi("SnacksDashboardIcon", { fg = C.fg_mid })
hi("SnacksDashboardDesc", { fg = C.fg })
hi("SnacksDashboardFooter", { fg = C.fg_dim })
hi("SnacksDashboardSpecial", { fg = C.fg_bright })
hi("SnacksDashboardTerminal", { fg = C.fg, bg = C.bg })
hi("SnacksPickerNormal", { fg = C.fg, bg = C.bg_alt })
hi("SnacksPickerBorder", { fg = C.fg_dim, bg = C.bg_alt })
hi("SnacksPickerTitle", { fg = C.fg_bright, bold = true })
hi("SnacksPickerFile", { fg = C.fg })
hi("SnacksPickerDir", { fg = C.fg_mid })
hi("SnacksPickerIcon", { fg = C.fg_mid })
hi("SnacksPickerCursorLine", { bg = C.bg_sel })
hi("SnacksPickerListCursorLine", { bg = C.bg_sel })
hi("SnacksPickerBoxCursorLine", { bg = C.bg_sel })
hi("SnacksPickerInputCursorLine", { bg = C.bg_sel })
hi("SnacksPickerPreviewCursorLine", { bg = C.bg_sel })

-- Noice / notify
hi("NoiceCmdlinePopup", { fg = C.fg, bg = C.bg_alt })
hi("NoiceCmdlinePopupBorder", { fg = C.fg_dim, bg = C.bg_alt })
hi("NoicePopup", { fg = C.fg, bg = C.bg_alt })
hi("NoicePopupBorder", { fg = C.fg_dim, bg = C.bg_alt })
hi("NotifyBackground", { fg = C.fg, bg = C.bg_alt })

-- which-key
hi("WhichKey", { fg = C.fg, bold = true })
hi("WhichKeyGroup", { fg = C.fg_mid, bold = true })
hi("WhichKeyDesc", { fg = C.fg })
hi("WhichKeySeparator", { fg = C.fg_dark })
hi("WhichKeyValue", { fg = C.fg_bright })
hi("WhichKeyBorder", { fg = C.fg_dim, bg = C.bg_alt })
hi("WhichKeyFloat", { bg = C.bg_alt })

-- Terminal colors (green monochrome)
for i, color in ipairs({
  C.bg,
  C.fg_dim,
  C.fg,
  C.fg_mid,
  C.fg_mid,
  C.fg_bright,
  C.fg,
  C.fg_bright,
  C.bg_soft,
  C.fg_dim,
  C.fg,
  C.fg_mid,
  C.fg_mid,
  C.fg_bright,
  C.fg,
  C.fg_bright,
}) do
  vim.g["terminal_color_" .. (i - 1)] = color
end
