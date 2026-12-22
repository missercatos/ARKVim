-- arkvim/latex_preview.lua — 在 Neovim 右侧 split 内预览 LaTeX PDF
--
-- 使用 Kitty 图形协议显示 pdftoppm 渲染的 PNG 页面：
--   * 图片 ID 使用独立高位段，避免与 Snacks.image / vim.ui.img 的内联公式图片 ID 冲突
--   * 自动放在当前源码窗口右侧，不抢焦点
--   * 保存自动编译或 <leader>k 编译成功后刷新页面
--   * 预览窗口里 j/n/PageDown 下一页，k/p/PageUp 上一页，r 刷新，q 关闭
--   * 支持 SyncTeX 正向搜索的页面跳转 + 半透明高亮框
--
-- 不依赖浏览器；终端不支持 Kitty 图形协议时给出提示。

local M = {}

local uv = vim.uv or vim.loop

local CACHE_DIR = vim.fn.stdpath("cache") .. "/arkvim/latex"

local function latex_settings()
  local ok, settings = pcall(require, "arkvim.settings")
  if not ok then
    return {}
  end
  return settings.get().latex or {}
end

-- Snacks.image 与 vim.ui.img 都用 "PID 相关高位 + 从 31 开始的计数器" 生成 Kitty 图片 ID，
-- 两边会撞号：内联公式图片会显示成右侧预览的 PDF 页面。这里给预览图片单独使用高位 ID 段。
local KITTY_ID_BASE = 0x40000000
local kitty_next_id = KITTY_ID_BASE

local function kitty_new_id()
  kitty_next_id = kitty_next_id + 1
  if kitty_next_id >= 0x7fffffff then
    kitty_next_id = KITTY_ID_BASE + 1
  end
  return kitty_next_id
end

local function ui_send(data)
  if vim.api.nvim_ui_send then
    vim.api.nvim_ui_send(data)
  else
    io.stdout:write(data)
  end
end

local function kitty_seq(control, payload)
  local keys = {}
  for k in pairs(control) do
    keys[#keys + 1] = k
  end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do
    parts[#parts + 1] = tostring(k) .. "=" .. tostring(control[k])
  end
  local head = "\027_G" .. table.concat(parts, ",")
  if payload and payload ~= "" then
    head = head .. ";" .. payload
  end
  return head .. "\027\\"
end

local function kitty_transmit(id, data)
  local chunk_size = 4096
  local b64 = vim.base64.encode(data)
  local pos, len = 1, #b64
  while pos <= len do
    local end_pos = math.min(pos + chunk_size - 1, len)
    local control = {}
    if pos == 1 then
      control.f = "100"
      control.a = "t"
      control.t = "d"
      control.i = id
      control.q = "2"
    end
    control.m = end_pos >= len and "0" or "1"
    ui_send(kitty_seq(control, b64:sub(pos, end_pos)))
    pos = end_pos + 1
  end
end

local function kitty_place(id, opts)
  local control = {
    a = "p",
    i = id,
    p = id,
    C = "1",
    q = "2",
  }
  if opts.width then
    control.c = opts.width
  end
  if opts.height then
    control.r = opts.height
  end
  if opts.zindex then
    control.z = opts.zindex
  end
  local cursor_save = "\0277"
  local cursor_hide = "\027[?25l"
  local cursor_move = string.format("\027[%d;%dH", opts.row or 1, opts.col or 1)
  local cursor_restore = "\0278"
  local cursor_show = "\027[?25h"
  ui_send(cursor_save .. cursor_hide .. cursor_move .. kitty_seq(control) .. cursor_restore .. cursor_show)
end

local function kitty_del(id)
  ui_send(kitty_seq({ a = "d", d = "i", i = id, q = "2" }))
end

local function kitty_set(data, opts)
  local id = kitty_new_id()
  kitty_transmit(id, data)
  kitty_place(id, opts)
  return id
end

--- 1x1 半透明橙色 PNG（用于高亮 SyncTeX 区域，Kitty 会缩放到目标矩形）
local HL_PNG_B64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAIGNIUk0AAHomAACAhAAA+gAAAIDoAAB1MAAA6mAAADqYAAAXcJy6UTwAAAAGYktHRAD/AP8A/6C9p5MAAAAldEVYdGRhdGU6Y3JlYXRlADIwMjYtMTItMTVUMTA6MTM6NDMrMDA6MDCQVYZCAAAAJXRFWHRkYXRlOm1vZGlmeQAyMDI2LTEyLTE1VDEwOjEzOjQzKzAwOjAw4Qg+/gAAACh0RVh0ZGF0ZTp0aW1lc3RhbXAAMjAyNi0xMi0xNVQxMDoxMzo0MyswMDowMLYdHyEAAAANSURBVAjXY/i/iiESAAZYAgNkdGmqAAAAAElFTkSuQmCC"
local hl_png_data ---@type string?

local S = {
  win = nil, ---@type integer?
  buf = nil, ---@type integer?
  main = nil, ---@type string?
  pdf = nil, ---@type string?
  page = 1,
  pages = 1,
  page_w = nil, ---@type number?
  page_h = nil, ---@type number?
  img_id = nil, ---@type integer?
  img_data = nil, ---@type string?
  px_w = nil, ---@type number?
  px_h = nil, ---@type number?
  geom = nil, ---@type table?
  hl_id = nil, ---@type integer?
  highlight = nil, ---@type table?
  png_path = nil, ---@type string?
  rendered_pdf = nil, ---@type string?
  rendered_page = nil, ---@type integer?
  seq = 0,
  rendering = false,
  proc = nil, ---@type vim.SystemObj?
  reposition_scheduled = false,
  augroup = nil, ---@type integer?
  supported = nil, ---@type boolean?
  support_err = nil, ---@type string?
}

local cell_cache ---@type { width: number, height: number }?

local function hl_png()
  if not hl_png_data then
    if vim.base64 and vim.base64.decode then
      hl_png_data = vim.base64.decode(HL_PNG_B64)
    else
      hl_png_data = vim.fn.base64decode(HL_PNG_B64)
    end
  end
  return hl_png_data --[[@as string]]
end

--- 终端单元格像素尺寸（Kitty 下通过 TIOCGWINSZ 取得，失败时按 9x18 估算）
local function cell_size()
  if cell_cache then
    return cell_cache
  end
  local dw, dh = 9, 18
  pcall(function()
    local ffi = require("ffi")
    pcall(ffi.cdef, [[
      typedef struct {
        unsigned short row;
        unsigned short col;
        unsigned short xpixel;
        unsigned short ypixel;
      } arkvim_winsize_t;
    ]])
    pcall(ffi.cdef, [[ int ioctl(int, int, ...); ]])
    if ffi.os == "Linux" then
      local sz = ffi.new("arkvim_winsize_t")
      if ffi.C.ioctl(1, 0x5413, sz) == 0
        and sz.col > 0 and sz.row > 0 and sz.xpixel > 0 and sz.ypixel > 0
      then
        dw = sz.xpixel / sz.col
        dh = sz.ypixel / sz.row
      end
    end
  end)
  cell_cache = { width = dw, height = dh }
  return cell_cache
end

local function read_file(path)
  local f = io.open(path, "rb")
  if not f then
    return nil
  end
  local data = f:read("*a")
  f:close()
  return data
end

local function png_dims(path)
  local f = io.open(path, "rb")
  if not f then
    return nil
  end
  local h = f:read(24)
  f:close()
  if not h or #h < 24 or h:sub(1, 8) ~= "\137PNG\r\n\26\n" then
    return nil
  end
  local w = h:byte(17) * 16777216 + h:byte(18) * 65536 + h:byte(19) * 256 + h:byte(20)
  local hh = h:byte(21) * 16777216 + h:byte(22) * 65536 + h:byte(23) * 256 + h:byte(24)
  return w, hh
end

local function img_del(id)
  if not id then
    return
  end
  pcall(kitty_del, id)
end

local function clear_img()
  if S.img_id then
    img_del(S.img_id)
    S.img_id = nil
  end
end

local function clear_hl()
  if S.hl_id then
    img_del(S.hl_id)
    S.hl_id = nil
  end
end

local function win_visible(win)
  if not (win and vim.api.nvim_win_is_valid(win)) then
    return false
  end
  if vim.api.nvim_win_get_tabpage(win) ~= vim.api.nvim_get_current_tabpage() then
    return false
  end
  local pos = vim.fn.win_screenpos(win)
  return pos and pos[1] > 0 and pos[2] > 0
end

local function window_geometry(win)
  if not win_visible(win) then
    return nil
  end
  if S.buf and vim.api.nvim_win_get_buf(win) ~= S.buf then
    return nil
  end
  local pos = vim.fn.win_screenpos(win)
  local info = vim.fn.getwininfo(win)[1]
  local textoff = (info and info.textoff) or 0
  local width = vim.api.nvim_win_get_width(win) - textoff
  local height = vim.api.nvim_win_get_height(win)
  if width < 1 or height < 1 then
    return nil
  end
  return {
    row = pos[1],
    col = pos[2] + textoff,
    width = width,
    height = height,
  }
end

--- 计算图片在窗口内的居中显示矩形（行列数）
local function layout_for(px_w, px_h, geo)
  local cell = cell_size()
  local img_cols = px_w / cell.width
  local img_rows = px_h / cell.height
  local scale = math.min(geo.width / img_cols, geo.height / img_rows)
  local w = math.max(1, math.floor(img_cols * scale))
  local h = math.max(1, math.floor(img_rows * scale))
  w = math.min(w, geo.width)
  h = math.min(h, geo.height)
  local xoff = math.floor((geo.width - w) / 2)
  local yoff = math.floor((geo.height - h) / 2)
  local opts = {
    row = geo.row + yoff,
    col = geo.col + xoff,
    width = w,
    height = h,
    zindex = 0,
  }
  local geom = {
    win = S.win,
    row = opts.row,
    col = opts.col,
    width = w,
    height = h,
    win_row = geo.row,
    win_col = geo.col,
    win_width = geo.width,
    win_height = geo.height,
    px_w = px_w,
    px_h = px_h,
  }
  return opts, geom
end

local function geom_equal(a, b)
  return a
    and b
    and a.win == b.win
    and a.row == b.row
    and a.col == b.col
    and a.width == b.width
    and a.height == b.height
    and a.win_row == b.win_row
    and a.win_col == b.win_col
    and a.win_width == b.win_width
    and a.win_height == b.win_height
end

local function set_image_data(data, px_w, px_h)
  clear_img()
  if not win_visible(S.win) then
    S.img_data, S.px_w, S.px_h = data, px_w, px_h
    S.geom = nil
    return true
  end
  local geo = window_geometry(S.win)
  if not geo then
    return false
  end
  local opts, geom = layout_for(px_w, px_h, geo)
  local ok, id = pcall(kitty_set, data, opts)
  if not ok or type(id) ~= "number" then
    vim.notify("LaTeX 预览：无法显示图片（" .. tostring(id) .. "）", vim.log.levels.ERROR, { title = "LaTeX" })
    return false
  end
  S.img_data, S.px_w, S.px_h = data, px_w, px_h
  S.img_id, S.geom = id, geom
  return true
end

local function apply_highlight()
  clear_hl()
  local hl = S.highlight
  if not (hl and S.img_id and S.geom) then
    return
  end
  if hl.page ~= S.page then
    return
  end
  local g = S.geom
  local pw = hl.page_w or S.page_w
  local ph = hl.page_h or S.page_h
  if not (pw and ph and pw > 0 and ph > 0) then
    return
  end
  local function clamp(v, lo, hi)
    return math.max(lo, math.min(v, hi))
  end
  local rx = clamp((hl.x or 0) / pw, 0, 1)
  local ry = clamp((hl.y or 0) / ph, 0, 1)
  local rw = clamp((hl.w or 0) / pw, 0, 1)
  local rh = clamp((hl.h or 0) / ph, 0, 1)
  local col = g.col + math.floor(g.width * rx)
  local row = g.row + math.floor(g.height * ry)
  local w = math.max(1, math.ceil(g.width * rw))
  local h = math.max(2, math.ceil(g.height * rh))
  if col > g.col + g.width - 1 or row > g.row + g.height - 1 then
    return
  end
  w = math.min(w, g.col + g.width - col)
  h = math.min(h, g.row + g.height - row)
  if w < 1 or h < 1 then
    return
  end
  local opts = { row = row, col = col, width = w, height = h, zindex = 1 }
  local ok, id = pcall(kitty_set, hl_png(), opts)
  if ok and type(id) == "number" then
    S.hl_id = id
  end
end

local function teardown()
  S.seq = S.seq + 1
  if S.proc then
    pcall(S.proc.kill, S.proc, 15)
    S.proc = nil
  end
  clear_img()
  clear_hl()
  if S.png_path then
    pcall(os.remove, S.png_path)
    S.png_path = nil
  end
  S.win = nil
  S.buf = nil
  S.main = nil
  S.pdf = nil
  S.page = 1
  S.pages = 1
  S.page_w = nil
  S.page_h = nil
  S.img_data = nil
  S.px_w = nil
  S.px_h = nil
  S.geom = nil
  S.highlight = nil
  S.rendered_pdf = nil
  S.rendered_page = nil
  S.rendering = false
  S.reposition_scheduled = false
end

local function reposition()
  local win = S.win
  if not (win and vim.api.nvim_win_is_valid(win)) then
    return
  end
  if not win_visible(win) then
    -- 切到别的 tab 时把图从屏幕上撤掉；切回来时用保存的 PNG 字节重新显示
    clear_img()
    clear_hl()
    S.geom = nil
    return
  end
  if not S.img_data then
    return
  end
  local geo = window_geometry(win)
  if not geo then
    return
  end
  local _, geom = layout_for(S.px_w, S.px_h, geo)
  local changed = false
  if not S.img_id or not geom_equal(S.geom, geom) then
    -- 布局变化/终端可能经历过清屏：重新传输 PNG 字节，避免终端已丢弃图片数据或 placement
    changed = set_image_data(S.img_data, S.px_w, S.px_h)
  end
  if changed or (S.highlight and not S.hl_id) then
    apply_highlight()
  elseif not S.highlight and S.hl_id then
    clear_hl()
  end
end

local function schedule_reposition()
  if S.reposition_scheduled then
    return
  end
  S.reposition_scheduled = true
  vim.schedule(function()
    S.reposition_scheduled = false
    reposition()
  end)
end

local function update_status()
  local win = S.win
  if not (win and vim.api.nvim_win_is_valid(win)) then
    return
  end
  local name = S.pdf and vim.fn.fnamemodify(S.pdf, ":t") or "PDF"
  local page = S.page or 1
  local pages = S.pages or 1
  local suffix = S.rendering and "  渲染中…" or ""
  local text = string.format(" PDF %s  [%d/%d]  j/k gg/G r q%s ", name, page, pages, suffix)
  text = text:gsub("%%", "%%%%")
  pcall(vim.api.nvim_set_option_value, "statusline", text, { win = win })
end

local function pdf_info(pdf)
  if vim.fn.executable("pdfinfo") ~= 1 then
    return nil
  end
  local obj = vim.system({ "pdfinfo", pdf }, { text = true })
  local ok, res = pcall(function()
    return obj:wait(3000)
  end)
  if not ok or not res or res.code ~= 0 then
    return nil
  end
  local out = res.stdout or ""
  local pages = tonumber(out:match("Pages:%s*(%d+)")) or 1
  local w, h = out:match("Page size:%s*([%d%.]+)%s*x%s*([%d%.]+)")
  return pages, tonumber(w), tonumber(h)
end

local function check_support()
  if S.supported ~= nil then
    return S.supported
  end
  if not (vim.ui and vim.ui.img and type(vim.ui.img._supported) == "function") then
    S.supported = false
    S.support_err = "需要 Neovim 0.13+ 的 Kitty 图形协议支持"
    return false
  end
  local ok, supported, msg = pcall(vim.ui.img._supported, { timeout = 800 })
  if ok and supported then
    S.supported = true
  else
    S.supported = false
    S.support_err = msg or "当前终端不支持 Kitty 图形协议（需要在 kitty 中运行）"
  end
  return S.supported
end

local function setup_autocmds()
  if S.augroup then
    return
  end
  local grp = vim.api.nvim_create_augroup("arkvim_latex_preview", { clear = true })
  S.augroup = grp

  vim.api.nvim_create_autocmd("VimResized", {
    group = grp,
    callback = function()
      cell_cache = nil
      -- 终端 resize 可能清屏：强制重新传输当前 PNG
      S.geom = nil
      schedule_reposition()
    end,
  })
  vim.api.nvim_create_autocmd(
    { "WinResized", "WinNew", "TabEnter", "TabLeave" },
    {
      group = grp,
      callback = function()
        if S.win then
          schedule_reposition()
        end
      end,
    }
  )
  vim.api.nvim_create_autocmd("WinClosed", {
    group = grp,
    callback = function(args)
      local closed = tonumber(args.match)
      if closed and S.win and closed == S.win then
        teardown()
      elseif S.win then
        schedule_reposition()
      end
    end,
  })
  vim.api.nvim_create_autocmd({ "BufWipeout", "BufDelete" }, {
    group = grp,
    callback = function(args)
      if S.buf and args.buf == S.buf then
        local win = S.win
        teardown()
        if win and vim.api.nvim_win_is_valid(win) then
          vim.schedule(function()
            if vim.api.nvim_win_is_valid(win) then
              pcall(vim.api.nvim_win_close, win, true)
            end
          end)
        end
      end
    end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = grp,
    callback = function()
      teardown()
    end,
  })
end

local function make_window(source_win)
  source_win = source_win or vim.api.nvim_get_current_win()
  if not vim.api.nvim_win_is_valid(source_win) then
    source_win = vim.api.nvim_get_current_win()
  end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].modifiable = true
  vim.bo[buf].filetype = "latexpreview"
  vim.bo[buf].syntax = ""
  local count = math.max(200, vim.o.lines + 50)
  local lines = {}
  for i = 1, count do
    lines[i] = ""
  end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
  vim.bo[buf].undolevels = -1

  pcall(vim.api.nvim_set_current_win, source_win)
  vim.cmd("rightbelow vsplit")
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(win, buf)

  local total = vim.o.columns
  local ratio = tonumber(latex_settings().preview_width_ratio) or 0.45
  ratio = math.max(0.1, math.min(0.9, ratio))
  local width = math.floor(total * ratio)
  width = math.max(30, math.min(width, total - 25))
  if total <= 55 then
    width = math.floor(total / 2)
  end
  width = math.max(1, math.min(width, total - 1))
  pcall(vim.api.nvim_win_set_width, win, width)

  local wo = vim.wo[win]
  wo.number = false
  wo.relativenumber = false
  wo.signcolumn = "no"
  wo.foldcolumn = "0"
  wo.statuscolumn = ""
  wo.foldenable = false
  wo.list = false
  wo.wrap = false
  wo.spell = false
  wo.cursorline = false
  wo.cursorcolumn = false
  wo.colorcolumn = ""
  wo.conceallevel = 0
  wo.winbar = ""
  wo.scrolloff = 0
  wo.sidescrolloff = 0
  wo.fillchars = "eob: "
  pcall(vim.api.nvim_win_set_cursor, win, { 1, 0 })

  S.win = win
  S.buf = buf

  local function map(lhs, rhs, desc)
    vim.keymap.set("n", lhs, rhs, { buffer = buf, silent = true, nowait = true, desc = desc })
  end
  map("q", function()
    M.close()
  end, "关闭 LaTeX 预览")
  map("<Esc>", function()
    M.close()
  end, "关闭 LaTeX 预览")
  local function next_page()
    M.goto_page((S.page or 1) + math.max(1, vim.v.count1))
  end
  local function prev_page()
    M.goto_page((S.page or 1) - math.max(1, vim.v.count1))
  end
  local function goto_first_page()
    M.goto_page(vim.v.count > 0 and vim.v.count or 1)
  end
  local function goto_last_page()
    M.goto_page(vim.v.count > 0 and vim.v.count or (S.pages or 1))
  end
  map("j", next_page, "下一页（支持 {count}j）")
  map("n", next_page, "下一页（支持 {count}n）")
  map("<PageDown>", next_page, "下一页")
  map("<Right>", next_page, "下一页")
  map("k", prev_page, "上一页（支持 {count}k）")
  map("p", prev_page, "上一页（支持 {count}p）")
  map("<PageUp>", prev_page, "上一页")
  map("<Left>", prev_page, "上一页")
  map("gg", goto_first_page, "第一页")
  map("G", goto_last_page, "最后一页（{count}G 跳到指定页）")
  map("r", function()
    M.refresh()
  end, "刷新预览")

  if source_win ~= win and vim.api.nvim_win_is_valid(source_win) then
    pcall(vim.api.nvim_set_current_win, source_win)
  end
  update_status()
  return win
end

local function ensure_window(source_win)
  if S.win and vim.api.nvim_win_is_valid(S.win) and S.buf and vim.api.nvim_buf_is_valid(S.buf) then
    local src = (source_win and vim.api.nvim_win_is_valid(source_win)) and source_win or vim.api.nvim_get_current_win()
    if vim.api.nvim_win_get_tabpage(S.win) == vim.api.nvim_win_get_tabpage(src) then
      return S.win
    end
    M.close()
  elseif S.win then
    teardown()
  end
  return make_window(source_win)
end

function M.close()
  local win, buf = S.win, S.buf
  teardown()
  if win and vim.api.nvim_win_is_valid(win) then
    pcall(vim.api.nvim_win_close, win, true)
  end
  if buf and vim.api.nvim_buf_is_valid(buf) then
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end
end

local function render_page(pdf, page)
  if vim.fn.executable("pdftoppm") ~= 1 then
    vim.notify("找不到 pdftoppm（poppler-utils），无法渲染 PDF 预览", vim.log.levels.ERROR, { title = "LaTeX" })
    return
  end
  vim.fn.mkdir(CACHE_DIR, "p")
  S.seq = S.seq + 1
  local seq = S.seq
  if S.proc then
    pcall(S.proc.kill, S.proc, 15)
    S.proc = nil
  end
  local target = string.format("%s/%s-p%d-%d", CACHE_DIR, vim.fn.sha256(pdf):sub(1, 10), page, seq)
  local dpi = tonumber(latex_settings().preview_dpi) or 150
  dpi = math.max(50, math.floor(dpi))
  local cmd = {
    "pdftoppm",
    "-png",
    "-f",
    tostring(page),
    "-l",
    tostring(page),
    "-singlefile",
    "-r",
    tostring(dpi),
    pdf,
    target,
  }
  S.rendering = true
  update_status()
  local proc
  proc = vim.system(cmd, { text = true }, function(res)
    vim.schedule(function()
      local png = target .. ".png"
      if seq ~= S.seq then
        pcall(os.remove, png)
        return
      end
      if S.proc == proc then
        S.proc = nil
      end
      S.rendering = false
      if res.code ~= 0 then
        update_status()
        local msg = (res.stderr or res.stdout or ""):gsub("%s+$", "")
        vim.notify(
          "PDF 预览渲染失败 (exit " .. tostring(res.code) .. ")\n" .. msg,
          vim.log.levels.ERROR,
          { title = "LaTeX" }
        )
        return
      end
      if S.pdf ~= pdf or S.page ~= page or not (S.win and vim.api.nvim_win_is_valid(S.win)) then
        pcall(os.remove, png)
        update_status()
        return
      end
      local data = read_file(png)
      local pw, ph = png_dims(png)
      if not (data and pw and ph) then
        pcall(os.remove, png)
        update_status()
        vim.notify("PDF 预览：无法读取渲染后的 PNG", vim.log.levels.ERROR, { title = "LaTeX" })
        return
      end
      local old_png = S.png_path
      if set_image_data(data, pw, ph) then
        S.rendered_pdf = pdf
        S.rendered_page = page
        S.png_path = png
        if old_png and old_png ~= png then
          pcall(os.remove, old_png)
        end
      else
        pcall(os.remove, png)
      end
      apply_highlight()
      update_status()
    end)
  end)
  S.proc = proc
end

--- 显示/刷新预览窗口
---@param main string 主 .tex 路径
---@param pdf string PDF 路径
---@param opts? { source_win?: integer, page?: integer, box?: table, keep_highlight?: boolean, reuse?: boolean }
function M.show(main, pdf, opts)
  opts = opts or {}
  if not main or not pdf or vim.fn.filereadable(pdf) ~= 1 then
    vim.notify("LaTeX 预览：找不到 PDF 文件，请先编译", vim.log.levels.WARN, { title = "LaTeX" })
    return false
  end
  if not check_support() then
    vim.notify("LaTeX 预览不可用：" .. (S.support_err or "终端不支持图片显示"), vim.log.levels.WARN, { title = "LaTeX" })
    return false
  end
  setup_autocmds()
  local src = opts.source_win
  if not (src and vim.api.nvim_win_is_valid(src)) then
    src = vim.api.nvim_get_current_win()
  end
  local win = ensure_window(src)
  if not win then
    return false
  end

  local retarget = S.main ~= main or S.pdf ~= pdf
  if retarget then
    clear_img()
    clear_hl()
    if S.png_path then
      pcall(os.remove, S.png_path)
      S.png_path = nil
    end
    S.img_data = nil
    S.px_w, S.px_h = nil, nil
    S.geom = nil
    S.highlight = nil
    S.rendered_pdf, S.rendered_page = nil, nil
    S.main, S.pdf = main, pdf
    S.page = 1
  end

  local pages, pw, ph = pdf_info(pdf)
  if pages then
    S.pages = pages
  end
  if pw and ph then
    S.page_w, S.page_h = pw, ph
  end

  local page = opts.page or S.page or 1
  page = math.max(1, math.min(page, S.pages or 1))
  S.page = page

  if opts.box then
    S.highlight = {
      page = opts.box.page or page,
      x = opts.box.x,
      y = opts.box.y,
      w = opts.box.w,
      h = opts.box.h,
      page_w = opts.box.page_w or S.page_w,
      page_h = opts.box.page_h or S.page_h,
    }
  elseif not opts.keep_highlight then
    S.highlight = nil
    clear_hl()
  end

  update_status()
  if opts.reuse and not retarget and S.rendered_pdf == pdf and S.rendered_page == page and not S.rendering then
    if win_visible(S.win) then
      reposition()
    end
    apply_highlight()
    return true
  end
  render_page(pdf, page)
  return true
end

function M.goto_page(page)
  if not S.pdf then
    return
  end
  local pages = S.pages or 1
  page = math.max(1, math.min(page, pages))
  if page == S.page and S.img_id and S.rendered_page == page and not S.rendering then
    return
  end
  S.page = page
  S.highlight = nil
  clear_hl()
  update_status()
  render_page(S.pdf, page)
end

function M.refresh()
  if not S.pdf then
    return
  end
  local pages, pw, ph = pdf_info(S.pdf)
  if pages then
    S.pages = pages
  end
  if pw and ph then
    S.page_w, S.page_h = pw, ph
  end
  S.page = math.max(1, math.min(S.page or 1, S.pages or 1))
  update_status()
  render_page(S.pdf, S.page)
end

function M.active_for(main)
  if not (S.win and vim.api.nvim_win_is_valid(S.win)) then
    return false
  end
  local normalized = vim.fn.fnamemodify(main, ":p")
  return S.main == main or S.main == normalized
end

function M.is_open()
  return S.win ~= nil and vim.api.nvim_win_is_valid(S.win)
end

--- 测试/调试用：读取当前预览状态
function M._state()
  return S
end

return M
