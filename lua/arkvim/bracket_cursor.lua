-- arkvim/bracket_cursor.lua — 匹配括号上的「第二光标」
--
-- 需求：
--   光标停在括号上时，与之配对的另一个括号也用「光标块」覆盖，像 VSCode /
--   IntelliJ 那样一眼可见；但不移动真实光标，离开括号或无配对时立即消失。
--   配色：
--     真实光标 = 光标底色 + 光标文字色（括号可见）
--     配对括号 = 括号原本的颜色当底色 + 光标文字色当字符色（加粗）
--   这样配对括号本身够亮、色相保留，字符也有足够对比度。
--
-- 做法：
--   CursorMoved / CursorMovedI 时用 searchpairpos() 找到配对，用 extmark
--   覆盖那个字符。extmark 优先级高于 rainbow-delimiters / treesitter。

local M = {}

local NS = vim.api.nvim_create_namespace("arkvim_bracket_cursor")
local HL = "ArkMatchBracket"
local FALLBACK_BG = 0xc2a878 -- 没有彩虹括号时的兜底底色（琥珀色）

-- 参与配对的括号；方向由光标处字符是否为左括号决定
local PAIRS = {
  ["("] = { open = "(", close = ")" },
  [")"] = { open = "(", close = ")" },
  ["["] = { open = "[", close = "]" },
  ["]"] = { open = "[", close = "]" },
  ["{"] = { open = "{", close = "}" },
  ["}"] = { open = "{", close = "}" },
}

local function hl_fg(name)
  if not name or name == "" then
    return nil
  end
  local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
  return ok and hl and hl.fg or nil
end

--- 真实光标里的文字颜色（Cursor 的 fg；reverse 时取 Normal 的 bg）
local function cursor_text_color()
  local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = "Cursor", link = false })
  if not ok or not hl then
    return 0x16161e
  end
  if hl.reverse then
    local nok, normal = pcall(vim.api.nvim_get_hl, 0, { name = "Normal", link = false })
    return nok and normal and normal.bg or 0x16161e
  end
  return hl.fg or 0x16161e
end

--- 匹配括号当前显示的颜色：优先彩虹括号的 extmark，其次 treesitter 括号色
---@param buf integer
---@param row integer 0-based
---@param col integer 0-based
local function bracket_color(buf, row, col)
  local ok, info = pcall(vim.inspect_pos, buf, row, col)
  if not ok or type(info) ~= "table" then
    return nil
  end

  for _, extmark in ipairs(info.extmarks or {}) do
    local group = extmark.opts and extmark.opts.hl_group
    if type(group) == "string" and group:match("^RainbowDelimiter") then
      local fg = hl_fg(group)
      if fg then
        return fg
      end
    end
  end

  for _, ts in ipairs(info.treesitter or {}) do
    if ts.capture == "punctuation.bracket" then
      local fg = hl_fg(ts.hl_group) or hl_fg(ts.hl_group_link)
      if fg then
        return fg
      end
    end
  end

  return nil
end

local function apply_hl(bg)
  vim.api.nvim_set_hl(0, HL, {
    fg = cursor_text_color(), -- 括号字符 = 光标里的文字色（深色，亮底上清晰）
    bg = bg or hl_fg("Constant") or FALLBACK_BG,
    bold = true,
  })
end

local function set_hl()
  apply_hl(nil)
end

--- 是否位于字符串/注释里（用 treesitter 判断；没有 parser 时不阻止）
---@param row integer 0-based
---@param col integer 0-based
local function in_string_or_comment(row, col)
  local ok, captures = pcall(vim.treesitter.get_captures_at_pos, 0, row, col)
  if not ok or type(captures) ~= "table" then
    return false
  end
  for _, capture in ipairs(captures) do
    local name = capture.capture or ""
    if name:match("^string") or name:match("^comment") or name:match("^character") then
      return true
    end
  end
  return false
end

local function clear(buf)
  if vim.api.nvim_buf_is_valid(buf) then
    vim.api.nvim_buf_clear_namespace(buf, NS, 0, -1)
  end
end

-- 闪烁状态：像真实光标一样，亮 500ms / 灭 500ms
local BLINK_MS = 500
local blink = {
  buf = nil,
  row = nil,
  col = nil,
  on = false,
  timer = nil,
}

local function render_mark(on)
  if not blink.buf or not vim.api.nvim_buf_is_valid(blink.buf) then
    return
  end
  clear(blink.buf)
  if on then
    vim.api.nvim_buf_set_extmark(blink.buf, NS, blink.row, blink.col, {
      end_col = blink.col + 1,
      hl_group = HL,
      priority = 1000, -- 盖住 rainbow-delimiters 的 extmark
    })
  end
end

local function stop_blink()
  if blink.timer then
    blink.timer:stop()
    blink.timer:close()
    blink.timer = nil
  end
  if blink.buf then
    clear(blink.buf)
  end
  blink.buf, blink.row, blink.col, blink.on = nil, nil, nil, false
end

local function start_blink(buf, row, col)
  stop_blink()
  blink.buf, blink.row, blink.col = buf, row, col
  blink.on = true
  render_mark(true)

  local timer = (vim.uv or vim.loop).new_timer()
  blink.timer = timer
  timer:start(
    BLINK_MS,
    BLINK_MS,
    vim.schedule_wrap(function()
      if not blink.buf or not vim.api.nvim_buf_is_valid(blink.buf) then
        stop_blink()
        return
      end
      blink.on = not blink.on
      render_mark(blink.on)
    end)
  )
end

local function update()
  local buf = vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  stop_blink()

  -- 终端、prompt、quickfix 等 buffer 不处理
  if vim.bo[buf].buftype ~= "" then
    return
  end

  local cursor = vim.api.nvim_win_get_cursor(0)
  local row, col = cursor[1] - 1, cursor[2]
  local line = vim.api.nvim_get_current_line()
  local char = line:sub(col + 1, col + 1)
  local pair = PAIRS[char]
  if not pair then
    return
  end

  -- 字符串/注释里的括号不当作代码括号
  if in_string_or_comment(row, col) then
    return
  end

  -- 光标在左括号上向后找，在右括号上向前找；\V 让括号按字面匹配
  local flags = (char == pair.open) and "nW" or "bnW"
  local found = vim.fn.searchpairpos("\\V" .. pair.open, "", "\\V" .. pair.close, flags, "", 0, 100)
  if found[1] <= 0 then
    return
  end

  local mrow, mcol = found[1] - 1, found[2] - 1
  if mrow == row and mcol == col then
    return
  end

  -- 用匹配括号原本的颜色做底色，光标文字色做字符色
  apply_hl(bracket_color(buf, mrow, mcol))
  start_blink(buf, mrow, mcol)
end

-- 合并同一轮事件里的多次 CursorMoved，避免重复计算
local pending = false
local function schedule_update()
  if pending then
    return
  end
  pending = true
  vim.schedule(function()
    pending = false
    update()
  end)
end

function M.setup()
  set_hl()

  local grp = vim.api.nvim_create_augroup("arkvim_bracket_cursor", { clear = true })

  vim.api.nvim_create_autocmd({
    "CursorMoved",
    "CursorMovedI",
    "TextChanged",
    "TextChangedI",
    "WinEnter",
    "BufEnter",
  }, {
    group = grp,
    callback = schedule_update,
  })

  -- 离开窗口/缓冲区时立即停掉闪烁并清掉
  vim.api.nvim_create_autocmd({ "WinLeave", "BufLeave" }, {
    group = grp,
    callback = stop_blink,
  })

  -- 失焦时停止，回来时重新计算
  vim.api.nvim_create_autocmd("FocusLost", {
    group = grp,
    callback = stop_blink,
  })
  vim.api.nvim_create_autocmd("FocusGained", {
    group = grp,
    callback = schedule_update,
  })

  -- 配色方案切换后重新计算（彩虹括号的颜色也会变）
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = grp,
    callback = function()
      set_hl()
      schedule_update()
    end,
  })
end

return M
