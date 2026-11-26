-- arkvim/variable_colors.lua — 给函数体内的变量上不同的淡色
--
-- LSP 的 semantic tokens 能告诉我们“这是一个变量”，但不会给不同变量不同颜色；
-- 它们通常都用 @lsp.type.variable 同一个高亮。
--
-- 这里在 LspTokenUpdate 时按“变量名”分配颜色：
--   * 同一个变量名（声明与所有使用处）颜色一致；
--   * 同一文件内不同变量名用不同颜色；
--   * 只处理 variable / parameter，不动函数名、类型、宏、字段；
--   * 跳过 defaultLibrary（stdout、errno 这类标准库符号）。
--
-- 颜色是低饱和的淡色，只是让相邻变量有一点区别，不会变成彩虹代码。

local M = {}

-- 8 个低饱和淡色（都偏浅，深色/透明背景下都可读）
local COLORS = {
  "#b8c0e0", -- 浅蓝
  "#a8c8d8", -- 钢青
  "#b0ccb8", -- 灰绿
  "#c8b8d8", -- 灰紫
  "#d0c0a8", -- 沙色
  "#c0c8e8", -- 长春花
  "#a8c0c0", -- 青灰
  "#c8b8c8", -- 灰玫瑰
}

-- buf -> { next = number, names = { [name] = idx } }
local assigned = {}

local function set_hl()
  for i, color in ipairs(COLORS) do
    vim.api.nvim_set_hl(0, "ArkVariable" .. i, { fg = color })
  end
end

local function color_for(buf, name)
  local state = assigned[buf]
  if not state then
    state = { next = 0, names = {} }
    assigned[buf] = state
  end

  local idx = state.names[name]
  if not idx then
    state.next = state.next + 1
    idx = ((state.next - 1) % #COLORS) + 1
    state.names[name] = idx
  end
  return "ArkVariable" .. idx
end

local function on_token(args)
  local data = args.data
  local token = data and data.token
  if not token then
    return
  end
  if token.type ~= "variable" and token.type ~= "parameter" then
    return
  end
  -- 标准库/内置符号保持主题色，避免满屏彩色
  if token.modifiers and token.modifiers.defaultLibrary then
    return
  end

  local buf = args.buf
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end

  local line = vim.api.nvim_buf_get_lines(buf, token.line, token.line + 1, false)[1]
  if not line then
    return
  end
  -- token 的 start_col/end_col 是 0-based，end_col 为独占
  local name = line:sub(token.start_col + 1, token.end_col)
  if name == "" then
    return
  end

  vim.lsp.semantic_tokens.highlight_token(token, buf, data.client_id, color_for(buf, name))
end

function M.setup()
  set_hl()

  local grp = vim.api.nvim_create_augroup("arkvim_variable_colors", { clear = true })

  vim.api.nvim_create_autocmd("LspTokenUpdate", {
    group = grp,
    callback = on_token,
  })

  -- 配色切换后重新定义颜色（固定色板，主要防止 :hi clear 清掉）
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = grp,
    callback = set_hl,
  })

  -- 缓冲区销毁后释放名字映射
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = grp,
    callback = function(args)
      assigned[args.buf] = nil
    end,
  })
end

return M
