-- arkvim/inline_hints/init.lua — 源码旁边的内联虚拟提示
--
-- 只给可见行加 extmark 的 inline 虚拟文本，不修改缓冲区内容，不影响编辑/保存。
-- 具体语言的数据在子模块里：
--   * latex.lua：LaTeX 命令 -> 符号/中文说明
--   * c.lua：C 标准库头文件/函数 -> 所属库 + 功能说明
--
-- 由 lua/config/lazy.lua 调用 setup()；FileType 时按语言挂载对应 provider。

local M = {}

local uv = vim.uv or vim.loop
local ns = vim.api.nvim_create_namespace("arkvim_inline_hints")

---@type table<string, { scan: fun(ctx: table): { lnum: integer, col: integer, text: string }[] }>
local providers = {}
---@type table<integer, table>
local attached = {}
---@type table<integer, boolean>
local pending = {}
local timer = uv.new_timer()
local scheduled = false

local function set_hl()
  vim.api.nvim_set_hl(0, "ArkInlineHint", { fg = "#8a94a8", nocombine = true })
end

local function visible_range(buf)
  local from, to = math.huge, 0
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_get_buf(win) == buf then
      local info = vim.fn.getwininfo(win)[1]
      if info then
        from = math.min(from, info.topline)
        to = math.max(to, info.botline)
      end
    end
  end
  if from == math.huge then
    return nil
  end
  local count = vim.api.nvim_buf_line_count(buf)
  from = math.max(1, from)
  to = math.min(count, to)
  if from > to then
    return nil
  end
  return from, to
end

local function render(buf)
  local prov = attached[buf]
  if not prov or not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_buf_is_loaded(buf) then
    return
  end
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local from, to = visible_range(buf)
  if not from then
    return
  end
  local lines = vim.api.nvim_buf_get_lines(buf, from - 1, to, false)
  local ok, hints = pcall(prov.scan, { buf = buf, from = from, to = to, lines = lines })
  if not ok or type(hints) ~= "table" then
    return
  end
  local count = vim.api.nvim_buf_line_count(buf)
  local seen = {}
  for _, h in ipairs(hints) do
    if type(h) == "table" then
      local lnum = h.lnum
      local col = h.col
      local text = h.text
      if
        type(lnum) == "number"
        and type(col) == "number"
        and type(text) == "string"
        and text ~= ""
        and lnum >= from
        and lnum <= to
        and lnum <= count
      then
        local line = vim.api.nvim_buf_get_lines(buf, lnum - 1, lnum, false)[1] or ""
        local key = tostring(lnum) .. ":" .. tostring(col)
        if col >= 0 and col <= #line and not seen[key] then
          seen[key] = true
          pcall(vim.api.nvim_buf_set_extmark, buf, ns, lnum - 1, col, {
            virt_text = { { " " .. text, "ArkInlineHint" } },
            virt_text_pos = "inline",
            hl_mode = "combine",
            priority = 10,
          })
        end
      end
    end
  end
end

local function flush()
  scheduled = false
  local bufs = {}
  for buf in pairs(pending) do
    bufs[#bufs + 1] = buf
  end
  pending = {}
  for _, buf in ipairs(bufs) do
    render(buf)
  end
end

local function schedule_update(buf)
  if not (type(buf) == "number" and buf > 0) then
    return
  end
  pending[buf] = true
  scheduled = true
  -- 真正的 debounce：连续输入/滚动时不断重置计时，停下来 80ms 后再刷新
  timer:stop()
  timer:start(
    80,
    0,
    vim.schedule_wrap(function()
      if not timer:is_closing() then
        flush()
      end
    end)
  )
end

local function schedule_all()
  for buf in pairs(attached) do
    if vim.api.nvim_buf_is_valid(buf) then
      schedule_update(buf)
    end
  end
end

local function attach_buf(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local prov = providers[vim.bo[buf].filetype]
  if prov then
    attached[buf] = prov
    schedule_update(buf)
  elseif attached[buf] then
    attached[buf] = nil
    pending[buf] = nil
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  end
end

--- 注册某个/某些 filetype 的内联提示提供者
---@param fts string|string[]
---@param provider { scan: fun(ctx: table): { lnum: integer, col: integer, text: string }[] }
function M.register(fts, provider)
  if type(fts) == "string" then
    fts = { fts }
  end
  for _, ft in ipairs(fts) do
    providers[ft] = provider
  end
end

function M.setup()
  set_hl()
  M.register({ "tex", "plaintex" }, require("arkvim.inline_hints.latex"))
  M.register({ "c" }, require("arkvim.inline_hints.c"))

  local grp = vim.api.nvim_create_augroup("arkvim_inline_hints", { clear = true })

  vim.api.nvim_create_autocmd("FileType", {
    group = grp,
    callback = function(args)
      attach_buf(args.buf)
    end,
  })

  vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter", "WinEnter" }, {
    group = grp,
    callback = function(args)
      if attached[args.buf] then
        schedule_update(args.buf)
      end
    end,
  })

  vim.api.nvim_create_autocmd("TabEnter", {
    group = grp,
    callback = schedule_all,
  })

  vim.api.nvim_create_autocmd("WinScrolled", {
    group = grp,
    callback = function(args)
      local buf = args.buf
      if type(buf) == "number" and buf > 0 and attached[buf] then
        schedule_update(buf)
      else
        schedule_all()
      end
    end,
  })

  vim.api.nvim_create_autocmd({ "WinResized", "VimResized" }, {
    group = grp,
    callback = schedule_all,
  })

  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP", "InsertLeave" }, {
    group = grp,
    callback = function(args)
      if attached[args.buf] then
        schedule_update(args.buf)
      end
    end,
  })

  vim.api.nvim_create_autocmd("BufWipeout", {
    group = grp,
    callback = function(args)
      attached[args.buf] = nil
      pending[args.buf] = nil
    end,
  })

  vim.api.nvim_create_autocmd("ColorScheme", {
    group = grp,
    callback = set_hl,
  })

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = grp,
    callback = function()
      if not timer:is_closing() then
        timer:stop()
        timer:close()
      end
    end,
  })

  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype ~= "" then
      attach_buf(buf)
    end
  end
end

return M
