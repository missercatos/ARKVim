-- arkvim/leetcode_extra.lua — LeetCode 题目增强
-- * 题面图片自动内嵌渲染（vim.ui.img / Kitty graphics）
-- * <leader>ft 右侧下方专属测试面板：左测试用例（可编辑）右结果输出
-- * 结果弹窗：通过显示用时/内存，未通过显示错误详情；q 关闭
-- * 计时器：<leader>fT 选择正向计时/倒计时，显示在右侧 winbar
-- * <leader>fl 切换语言、<leader>fr 刷新题目、<leader>fk 查看上次结果
local M = {}

local uv = vim.uv or vim.loop

local state = {
  images = {}, -- buf -> { gen, items, ids, augroup }
  panels = {}, -- q -> panel
  last_results = {}, -- q -> item
  popup = {},
  timer = { active = false, mode = nil, elapsed = 0, remaining = 0, handle = nil, finished = false, paused = false },
  pages = {}, -- q -> { page = "question"|"solution", sol_buf, sol_title, sol_slug }
  setup_done = false,
}

local IMG_CACHE = vim.fn.stdpath("cache") .. "/arkvim/leetcode_images"
local downloading = {}
local cell_cache
local supported_cache
local apply_description_images
local update_page_winbar
local buffer_keymaps
local refresh_records_after_submit

local function setup_highlights()
  vim.api.nvim_set_hl(0, "LeetCodeLang", { fg = "#7aa2f7", bg = "#24283b", bold = true })
  vim.api.nvim_set_hl(0, "LeetCodeTimer", { fg = "#1a1b26", bg = "#7aa2f7", bold = true })
  vim.api.nvim_set_hl(0, "LeetCodeTimerWarn", { fg = "#1a1b26", bg = "#f7768e", bold = true })
  vim.api.nvim_set_hl(0, "LeetCodeTimerPaused", { fg = "#1a1b26", bg = "#e0af68", bold = true })
  vim.api.nvim_set_hl(0, "LeetCodeTabActive", { fg = "#1a1b26", bg = "#7aa2f7", bold = true })
  vim.api.nvim_set_hl(0, "LeetCodeTabInactive", { fg = "#7aa2f7", bg = "#24283b" })
  vim.api.nvim_set_hl(0, "LeetCodePanelTitle", { fg = "#7aa2f7", bold = true })
  vim.api.nvim_set_hl(0, "LeetCodePanelKey", { fg = "#7aa2f7" })
  vim.api.nvim_set_hl(0, "LeetResultOk", { fg = "#9ece6a", bold = true })
  vim.api.nvim_set_hl(0, "LeetResultErr", { fg = "#f7768e", bold = true })
  vim.api.nvim_set_hl(0, "LeetResultWarn", { fg = "#e0af68", bold = true })
  vim.api.nvim_set_hl(0, "LeetResultInfo", { fg = "#7aa2f7" })
  vim.api.nvim_set_hl(0, "LeetResultDim", { fg = "#a9b1d6" })
  vim.api.nvim_set_hl(0, "LeetCodeRecordsTitle", { link = "Title" })
  vim.api.nvim_set_hl(0, "LeetCodeRecordsHeader", { link = "Function" })
  vim.api.nvim_set_hl(0, "LeetCodeRecordsBorder", { link = "Comment" })
  vim.api.nvim_set_hl(0, "LeetCodeRecordsDim", { link = "Comment" })
  vim.api.nvim_set_hl(0, "LeetCodeRecordsInfo", { link = "DiagnosticInfo" })
  vim.api.nvim_set_hl(0, "LeetCodeRecordsRateOk", { link = "DiagnosticOk" })
  vim.api.nvim_set_hl(0, "LeetCodeRecordsRateWarn", { link = "DiagnosticWarn" })
  vim.api.nvim_set_hl(0, "LeetCodeRecordsRateErr", { link = "DiagnosticError" })
end

---------------------------------------------------------------------------
-- 通用工具
---------------------------------------------------------------------------

local function is_nil(v)
  return v == nil or v == vim.NIL
end

local function str(v)
  if is_nil(v) then
    return ""
  end
  if type(v) == "table" then
    local ok, out = pcall(vim.json.encode, v)
    if ok then
      return out
    end
    return vim.inspect(v)
  end
  return tostring(v)
end

local function split_lines(s)
  s = str(s)
  if s == "" then
    return {}
  end
  return vim.split(s:gsub("\r\n", "\n"), "\n", { plain = true })
end

local function current_questions()
  if _Lc_state and _Lc_state.questions then
    return _Lc_state.questions
  end
  return {}
end

local function find_question_by_buf(buf)
  for _, q in ipairs(current_questions()) do
    if q.bufnr == buf then
      return q
    end
    if q.description and q.description.bufnr == buf then
      return q
    end
    local p = state.panels[q]
    if p and (p.tc_buf == buf or p.res_buf == buf) then
      return q
    end
    local pg = state.pages[q]
    if pg and pg.items then
      for _, it in ipairs(pg.items) do
        if it.buf == buf then
          return q
        end
      end
    end
  end
end

local function current_question()
  local ok, utils = pcall(require, "leetcode.utils")
  if not ok then
    return nil
  end
  local ok2, q = pcall(utils.curr_question)
  if ok2 then
    return q
  end
end

local function buf_set_opts(buf, opts)
  for k, v in pairs(opts) do
    pcall(vim.api.nvim_set_option_value, k, v, { buf = buf })
  end
end

local function win_set_opts(win, opts)
  for k, v in pairs(opts) do
    pcall(vim.api.nvim_set_option_value, k, v, { win = win })
  end
end

local function focus_win(win)
  if win and vim.api.nvim_win_is_valid(win) then
    pcall(vim.api.nvim_set_current_win, win)
    return true
  end
  return false
end

---------------------------------------------------------------------------
-- 计时器 + winbar
---------------------------------------------------------------------------

local function format_duration(sec)
  sec = math.max(0, math.floor(sec or 0))
  return string.format("%02d:%02d", math.floor(sec / 60), sec % 60)
end

local function timer_text()
  local t = state.timer
  if t.finished and t.mode == "down" then
    return "00:00"
  end
  if not t.active then
    return ""
  end
  if t.mode == "up" then
    return format_duration(t.elapsed)
  end
  return format_duration(t.remaining)
end

local function lang_label(q)
  local ok, utils = pcall(require, "leetcode.utils")
  if ok then
    local ok2, lang = pcall(utils.get_lang, q.lang)
    if ok2 and lang then
      return (lang.icon or "") .. " " .. (lang.lang or q.lang)
    end
  end
  return q.lang or ""
end

function M.update_winbar(q)
  if not (q and q.winid and vim.api.nvim_win_is_valid(q.winid)) then
    return
  end
  local bar = "%#LeetCodeLang# " .. lang_label(q) .. " %*"
  local text = timer_text()
  if text ~= "" then
    local hl = "LeetCodeTimer"
    local icon = state.timer.paused and "" or ""
    if state.timer.paused then
      hl = "LeetCodeTimerPaused"
    elseif state.timer.finished or (state.timer.mode == "down" and state.timer.remaining <= 60 and state.timer.active) then
      hl = "LeetCodeTimerWarn"
    end
    bar = bar .. "%=" .. "%#" .. hl .. "# " .. icon .. " " .. text .. " %*"
  end
  pcall(vim.api.nvim_set_option_value, "winbar", bar, { win = q.winid })
end

local function update_all_winbars()
  for _, q in ipairs(current_questions()) do
    M.update_winbar(q)
  end
  pcall(vim.cmd, "redrawstatus")
end

local function stop_timer()
  local t = state.timer
  if t.handle then
    t.handle:stop()
    if not t.handle:is_closing() then
      t.handle:close()
    end
    t.handle = nil
  end
  t.active = false
  t.finished = false
  t.paused = false
  t.mode = nil
  t.elapsed = 0
  t.remaining = 0
  update_all_winbars()
end

local function start_timer(mode, seconds)
  stop_timer()
  local t = state.timer
  t.mode = mode
  t.active = true
  t.elapsed = 0
  t.remaining = seconds or 0
  t.finished = false
  t.paused = false
  t.handle = uv.new_timer()
  t.handle:start(0, 1000, vim.schedule_wrap(function()
    if not t.active or t.paused then
      return
    end
    if t.mode == "up" then
      t.elapsed = t.elapsed + 1
    else
      t.remaining = t.remaining - 1
      if t.remaining <= 0 then
        t.remaining = 0
        t.active = false
        t.finished = true
        if t.handle then
          t.handle:stop()
        end
        vim.notify("LeetCode 倒计时结束", vim.log.levels.INFO, { title = "leetcode.nvim" })
      end
    end
    update_all_winbars()
  end))
  update_all_winbars()
end

function M.timer_menu()
  local choices = {
    "正向计时",
    "倒计时",
  }
  if state.timer.active then
    table.insert(choices, state.timer.paused and "继续计时" or "暂停计时")
  end
  table.insert(choices, "停止计时")
  vim.ui.select(choices, {
    prompt = "LeetCode 计时器",
    format_item = function(x)
      if state.timer.active and state.timer.mode == "up" and x == "正向计时" then
        return "正向计时（" .. format_duration(state.timer.elapsed) .. (state.timer.paused and " 已暂停" or "") .. "）"
      elseif state.timer.active and state.timer.mode == "down" and x == "倒计时" then
        return "倒计时（" .. format_duration(state.timer.remaining) .. (state.timer.paused and " 已暂停" or "") .. "）"
      end
      return x
    end,
  }, function(choice)
    if not choice then
      return
    end
    if choice == "正向计时" then
      start_timer("up")
      vim.notify("LeetCode 正向计时开始", vim.log.levels.INFO, { title = "leetcode.nvim" })
    elseif choice == "倒计时" then
      vim.ui.input({ prompt = "倒计时分钟数: ", default = "25" }, function(input)
        local mins = tonumber((input or ""):match("^%s*(.-)%s*$"))
        if not mins or mins <= 0 then
          if input ~= nil then
            vim.notify("无效的分钟数", vim.log.levels.WARN, { title = "leetcode.nvim" })
          end
          return
        end
        start_timer("down", math.floor(mins * 60))
        vim.notify("LeetCode 倒计时开始: " .. format_duration(math.floor(mins * 60)), vim.log.levels.INFO, { title = "leetcode.nvim" })
      end)
    elseif choice == "暂停计时" then
      if state.timer.active and not state.timer.paused then
        state.timer.paused = true
        update_all_winbars()
        vim.notify("LeetCode 计时器已暂停", vim.log.levels.INFO, { title = "leetcode.nvim" })
      end
    elseif choice == "继续计时" then
      if state.timer.active and state.timer.paused then
        state.timer.paused = false
        update_all_winbars()
        vim.notify("LeetCode 计时器继续", vim.log.levels.INFO, { title = "leetcode.nvim" })
      end
    elseif choice == "停止计时" then
      stop_timer()
      vim.notify("LeetCode 计时器已停止", vim.log.levels.INFO, { title = "leetcode.nvim" })
    end
  end)
end

---------------------------------------------------------------------------
-- 题面图片渲染
---------------------------------------------------------------------------

local function img_supported()
  if supported_cache ~= nil then
    return supported_cache
  end
  supported_cache = false
  if not (vim.ui and vim.ui.img and vim.ui.img.set and type(vim.ui.img._supported) == "function") then
    return false
  end
  local ok, supported = pcall(vim.ui.img._supported, { timeout = 400 })
  supported_cache = ok and supported == true
  return supported_cache
end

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
      } arkvim_lc_winsize_t;
    ]])
    pcall(ffi.cdef, [[ int ioctl(int, int, ...); ]])
    if ffi.os == "Linux" then
      local sz = ffi.new("arkvim_lc_winsize_t")
      if ffi.C.ioctl(1, 0x5413, sz) == 0 and sz.col > 0 and sz.row > 0 and sz.xpixel > 0 and sz.ypixel > 0 then
        dw = sz.xpixel / sz.col
        dh = sz.ypixel / sz.row
      end
    end
  end)
  cell_cache = { width = dw, height = dh }
  return cell_cache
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

local function read_file(path)
  local f = io.open(path, "rb")
  if not f then
    return nil
  end
  local data = f:read("*a")
  f:close()
  return data
end

local function ensure_image(url, cb)
  local hash = vim.fn.sha256(url):sub(1, 24)
  local png = IMG_CACHE .. "/" .. hash .. ".png"
  if vim.fn.filereadable(png) == 1 then
    cb(png)
    return
  end
  if downloading[url] then
    table.insert(downloading[url], cb)
    return
  end
  downloading[url] = { cb }
  vim.fn.mkdir(IMG_CACHE, "p")
  local tmp = IMG_CACHE .. "/" .. hash .. ".download"
  vim.system({
    "curl",
    "-fsSL",
    "--max-time",
    "25",
    "-A",
    "Mozilla/5.0 (X11; Linux x86_64) Gecko/20100101 Firefox/123.0",
    "-o",
    tmp,
    url,
  }, {}, function(res)
    vim.schedule(function()
      local ok = false
      if res.code == 0 and vim.fn.filereadable(tmp) == 1 then
        local head = read_file(tmp)
        head = head and head:sub(1, 8) or ""
        if head == "\137PNG\r\n\26\n" then
          os.rename(tmp, png)
          ok = vim.fn.filereadable(png) == 1
        else
          -- 非 PNG 用 magick/convert 转成 PNG
          local convert = vim.fn.executable("magick") == 1 and "magick"
            or (vim.fn.executable("convert") == 1 and "convert" or nil)
          if convert then
            local cmd = convert == "magick" and { "magick", tmp, "png:" .. png }
              or { "convert", tmp, png }
            local out = vim.system(cmd, { text = true }):wait(15000)
            ok = out.code == 0 and vim.fn.filereadable(png) == 1
          end
        end
      end
      if not ok then
        pcall(os.remove, tmp)
      end
      local cbs = downloading[url] or {}
      downloading[url] = nil
      for _, fn in ipairs(cbs) do
        pcall(fn, ok and png or nil)
      end
    end)
  end)
end

local function clear_placed_images(entry)
  for _, p in ipairs(entry.placements or {}) do
    pcall(vim.ui.img.del, p.id)
  end
  entry.placements = {}
  for _, id in ipairs(entry.ids or {}) do
    pcall(vim.ui.img.del, id)
  end
  entry.ids = {}
end

local function buf_windows(buf)
  local wins = {}
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return wins
  end
  local tab = vim.api.nvim_get_current_tabpage()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
      local cfg = vim.api.nvim_win_get_config(win)
      if cfg.relative == "" then
        wins[#wins + 1] = win
      end
    end
  end
  return wins
end

local function first_buf_window(buf)
  local wins = buf_windows(buf)
  return wins[1]
end

-- 把题面图片强绑定到显示题面 buffer 的所有窗口：
-- 每次窗口布局/滚动/切换都重新计算，窗口不再显示该 buffer 时立即移除图片。
local function floating_overlay_rects()
  local rects = {}
  local tab = vim.api.nvim_get_current_tabpage()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
    if vim.api.nvim_win_is_valid(win) then
      local cfg = vim.api.nvim_win_get_config(win)
      if cfg.relative ~= "" or vim.fn.win_gettype(win) == "popup" then
        local info = vim.fn.getwininfo(win)[1]
        if info and info.winrow and info.wincol and info.width and info.height then
          rects[#rects + 1] = {
            top = info.winrow,
            left = info.wincol,
            bottom = info.winrow + info.height - 1,
            right = info.wincol + info.width - 1,
          }
        end
      end
    end
  end
  return rects
end

local function rect_overlaps_any(rect, overlays)
  for _, o in ipairs(overlays) do
    if not (rect.bottom < o.top or rect.top > o.bottom or rect.right < o.left or rect.left > o.right) then
      return true
    end
  end
  return false
end

local function place_description_images(buf)
  local entry = state.images[buf]
  if not entry then
    return
  end
  if not vim.api.nvim_buf_is_valid(buf) then
    clear_placed_images(entry)
    return
  end
  local desired = {}
  local overlays = floating_overlay_rects()
  if #entry.items > 0 then
    for _, win in ipairs(buf_windows(buf)) do
      local info = vim.fn.getwininfo(win)[1]
      local pos = info and vim.fn.win_screenpos(win) or nil
      if info and pos and pos[1] > 0 and pos[2] > 0 then
        local textoff = info.textoff or 0
        local width = vim.api.nvim_win_get_width(win) - textoff
        local height = vim.api.nvim_win_get_height(win)
        if width >= 5 and height >= 2 then
          local base_row, base_col = pos[1], pos[2] + textoff
          local bottom = base_row + height - 1
          for _, item in ipairs(entry.items) do
            if item.data and item.cols > 0 and item.rows > 0 then
              local sp = vim.fn.screenpos(win, item.line_start, 1)
              if sp and sp.row and sp.row >= base_row and sp.row <= bottom then
                if sp.row + item.rows - 1 <= bottom then
                  local col = base_col + math.max(0, math.floor((width - item.cols) / 2))
                  local rect = {
                    top = sp.row,
                    left = col,
                    bottom = sp.row + item.rows - 1,
                    right = col + item.cols - 1,
                  }
                  if not rect_overlaps_any(rect, overlays) then
                    desired[#desired + 1] = {
                      key = tostring(win) .. ":" .. tostring(item.id or item.line_start),
                      win = win,
                      row = sp.row,
                      col = col,
                      width = item.cols,
                      height = item.rows,
                      data = item.data,
                    }
                  end
                end
              end
            end
          end
        end
      end
    end
  end

  local old = {}
  for _, p in ipairs(entry.placements or {}) do
    old[p.key] = p
  end
  local new = {}
  for _, d in ipairs(desired) do
    local p = old[d.key]
    if p and p.win == d.win and p.row == d.row and p.col == d.col and p.width == d.width and p.height == d.height then
      old[d.key] = nil
      new[#new + 1] = p
    else
      if p then
        pcall(vim.ui.img.del, p.id)
        old[d.key] = nil
      end
      local ok, id = pcall(vim.ui.img.set, d.data, {
        row = d.row,
        col = d.col,
        width = d.width,
        height = d.height,
        zindex = 12,
      })
      if ok and type(id) == "number" then
        d.id = id
        new[#new + 1] = d
      end
    end
  end
  for _, p in pairs(old) do
    pcall(vim.ui.img.del, p.id)
  end
  entry.placements = new
end

local image_refresh_scheduled = false
local function schedule_all_images()
  if image_refresh_scheduled then
    return
  end
  image_refresh_scheduled = true
  vim.schedule(function()
    image_refresh_scheduled = false
    for buf, entry in pairs(state.images) do
      if vim.api.nvim_buf_is_valid(buf) then
        place_description_images(buf)
      else
        clear_placed_images(entry)
        state.images[buf] = nil
      end
    end
  end)
end

local function ensure_image_autocmds(buf, q)
  local entry = state.images[buf]
  if entry.augroup then
    return
  end
  local grp = vim.api.nvim_create_augroup("arkvim_leetcode_img_" .. buf, { clear = true })
  entry.augroup = grp
  vim.api.nvim_create_autocmd(
    { "WinScrolled", "WinResized", "VimResized", "BufWinEnter", "WinEnter", "BufWinLeave" },
    { group = grp, buffer = buf, callback = schedule_all_images }
  )
  vim.api.nvim_create_autocmd({ "BufWipeout", "BufDelete" }, {
    group = grp,
    buffer = buf,
    once = true,
    callback = function()
      local e = state.images[buf]
      if e then
        clear_placed_images(e)
        if e.augroup then
          pcall(vim.api.nvim_del_augroup_by_id, e.augroup)
        end
      end
      state.images[buf] = nil
    end,
  })
end

function M.render_description_images(q)
  local desc = q.description
  if not (desc and desc.bufnr and vim.api.nvim_buf_is_valid(desc.bufnr)) then
    return
  end
  if not img_supported() then
    return
  end
  local buf, win = desc.bufnr, desc.winid
  if not (win and vim.api.nvim_win_is_valid(win)) then
    return
  end
  local entry = state.images[buf]
  if not entry then
    entry = { gen = 0, items = {}, placements = {}, ids = {}, augroup = nil }
    state.images[buf] = entry
    ensure_image_autocmds(buf, q)
  end
  clear_placed_images(entry)
  entry.gen = entry.gen + 1
  local gen = entry.gen
  entry.items = {}

  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local found = {}
  for i, line in ipairs(lines) do
    local url = line:match("%[img%]%(([^%)]+)%)")
      or line:match("!%[[^%]]*%]%(([^%)]+)%)")
      or line:match('<img[^>]-src="([^"]+)"')
    if url then
      url = url:gsub("：", ":"):gsub("^%s+", ""):gsub("%s+$", "")
      if url:match("^https?://") then
        found[#found + 1] = { line = i, url = url }
      end
    end
  end
  if #found == 0 then
    return
  end

  local pending = #found
  local results = {}
  for idx, item in ipairs(found) do
    ensure_image(item.url, function(path)
      results[idx] = path
      pending = pending - 1
      if pending == 0 then
        vim.schedule(function()
          local cur = state.images[buf]
          if not cur or cur.gen ~= gen then
            return
          end
          if not vim.api.nvim_buf_is_valid(buf) then
            return
          end
          apply_description_images(q, buf, win, found, results, gen)
        end)
      end
    end)
  end
end

apply_description_images = function(q, buf, win, found, results, gen)
  local entry = state.images[buf]
  if not entry or entry.gen ~= gen then
    return
  end
  local target_win = (win and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf and win)
    or first_buf_window(buf)
  if not target_win then
    return
  end
  local info = vim.fn.getwininfo(target_win)[1]
  if not info then
    return
  end
  local textoff = info.textoff or 0
  local avail_cols = math.max(20, vim.api.nvim_win_get_width(target_win) - textoff - 2)
  local cell = cell_size()
  local items = {}
  local old_mod = vim.api.nvim_get_option_value("modifiable", { buf = buf })
  local old_ul = vim.api.nvim_get_option_value("undolevels", { buf = buf })
  pcall(vim.api.nvim_set_option_value, "modifiable", true, { buf = buf })
  pcall(vim.api.nvim_set_option_value, "undolevels", -1, { buf = buf })

  -- 从底向上替换，避免行号偏移
  for idx = #found, 1, -1 do
    local f = found[idx]
    local png = results[idx]
    if png then
      local pw, ph = png_dims(png)
      local data = read_file(png)
      if pw and ph and data and pw > 0 and ph > 0 then
        local nat_cols = pw / cell.width
        local nat_rows = ph / cell.height
        local max_rows = math.min(18, math.max(4, math.floor(vim.o.lines * 0.32)))
        local scale = math.min(avail_cols / math.max(nat_cols, 1), max_rows / math.max(nat_rows, 1), 1.25)
        local cols = math.max(4, math.floor(nat_cols * scale))
        local rows = math.max(1, math.floor(nat_rows * scale))
        cols = math.min(cols, avail_cols)
        rows = math.max(1, math.min(rows, max_rows))
        local blanks = {}
        for i = 1, rows do
          blanks[i] = ""
        end
        vim.api.nvim_buf_set_lines(buf, f.line - 1, f.line, false, { " 图片", unpack(blanks) })
        items[#items + 1] = {
          id = idx,
          line_start = f.line + 1,
          cols = cols,
          rows = rows,
          data = data,
        }
      end
    end
  end
  pcall(vim.api.nvim_set_option_value, "modifiable", old_mod, { buf = buf })
  pcall(vim.api.nvim_set_option_value, "undolevels", old_ul, { buf = buf })
  table.sort(items, function(a, b)
    return a.line_start < b.line_start
  end)
  entry.items = items
  place_description_images(buf)
end

local function wrap_description(q)
  local desc = q.description
  if not desc or desc._arkvim_extra_wrapped then
    return
  end
  desc._arkvim_extra_wrapped = true
  local orig_draw = desc.draw
  desc.draw = function(self, ...)
    local res = orig_draw(self, ...)
    vim.schedule(function()
      if q.description and q.description.bufnr and vim.api.nvim_buf_is_valid(q.description.bufnr) then
        M.render_description_images(q)
      end
    end)
    return res
  end
end

---------------------------------------------------------------------------
-- 结果格式化
---------------------------------------------------------------------------

local function testcase_inputs(q, item)
  local p = state.panels[q]
  if p and p.tc_buf and vim.api.nvim_buf_is_valid(p.tc_buf) then
    local lines = vim.api.nvim_buf_get_lines(p.tc_buf, 0, -1, false)
    local cases, cur = {}, {}
    for _, l in ipairs(lines) do
      if l == "" and #cur > 0 then
        cases[#cases + 1] = table.concat(cur, "\n")
        cur = {}
      else
        cur[#cur + 1] = l
      end
    end
    if #cur > 0 then
      cases[#cases + 1] = table.concat(cur, "\n")
    end
    if #cases > 0 then
      return cases
    end
  end
  local cases = {}
  for _, c in ipairs(q.q.testcase_list or {}) do
    cases[#cases + 1] = str(c)
  end
  return cases
end

local function format_result(item, q)
  local lines, hls = {}, {}
  local function add(text, hl)
    text = str(text):gsub("\r$", "")
    lines[#lines + 1] = text
    hls[#hls + 1] = hl
  end

  local success = item._ and item._.success
  local submission = item._ and item._.submission
  local title = item.status_msg
  if is_nil(title) or str(title) == "" then
    title = item._ and item._.title or "Result"
    title = str(title):gsub("^%S+%s+", "")
  end
  add((success and " " or " ") .. str(title), success and "LeetResultOk" or "LeetResultErr")

  local total = tonumber(not is_nil(item.total_testcases) and item.total_testcases or nil)
  local correct = tonumber(not is_nil(item.total_correct) and item.total_correct or nil)
  if total and total > 0 then
    add(string.format("通过测试点: %d/%d", correct or 0, total), (correct == total) and "LeetResultOk" or "LeetResultWarn")
    local cr = item.compare_result
    if type(cr) == "string" and cr ~= "" then
      local passed, failed = {}, {}
      for i = 1, #cr do
        if cr:sub(i, i) == "1" then
          passed[#passed + 1] = tostring(i)
        else
          failed[#failed + 1] = tostring(i)
        end
      end
      if #passed > 0 then
        if #passed == total or #passed > 20 then
          add(("通过: 全部 %d 个测试点"):format(#passed), "LeetResultOk")
        else
          add("通过: " .. table.concat(passed, ", "), "LeetResultOk")
        end
      end
      if #failed > 0 then
        local shown = {}
        for i = 1, math.min(#failed, 20) do
          shown[i] = failed[i]
        end
        local suffix = #failed > 20 and (" 等 " .. #failed .. " 个") or ""
        add("未通过: " .. table.concat(shown, ", ") .. suffix, "LeetResultErr")
      end
    end
  end

  if submission then
    local rt = item.display_runtime
    if is_nil(rt) or rt == "" then
      if not is_nil(item.status_runtime) then
        rt = vim.split(str(item.status_runtime), " ")[1]
      end
    end
    if not is_nil(rt) and str(rt) ~= "" then
      local t = str(rt)
      if not t:lower():find("ms") then
        t = t .. " ms"
      end
      add("执行用时: " .. t, "LeetResultInfo")
    end
    if not is_nil(item.status_memory) and str(item.status_memory) ~= "" then
      local mem = str(item.status_memory):gsub("(%d+)%s*(%a+)", "%1 %2")
      add("消耗内存: " .. mem, "LeetResultInfo")
    end
  elseif not is_nil(item.status_runtime) and str(item.status_runtime) ~= "" then
    add("运行用时: " .. str(item.status_runtime), "LeetResultInfo")
  end

  local code = item.status_code
  if code == 11 then
    add("")
    add("未通过的测试用例:", "LeetResultErr")
    local input = not is_nil(item.input_formatted) and item.input_formatted or item.last_testcase or item.input
    if not is_nil(input) and str(input) ~= "" then
      for _, l in ipairs(split_lines(input)) do
        add("  输入: " .. l, "LeetResultDim")
      end
    end
    if not is_nil(item.code_output) then
      for _, l in ipairs(split_lines(item.code_output)) do
        add("  输出: " .. l, "LeetResultErr")
      end
    end
    if not is_nil(item.expected_output) then
      for _, l in ipairs(split_lines(item.expected_output)) do
        add("  期望: " .. l, "LeetResultOk")
      end
    end
    if not is_nil(item.std_output) and str(item.std_output) ~= "" then
      for _, l in ipairs(split_lines(item.std_output)) do
        add("  标准输出: " .. l, "LeetResultDim")
      end
    end
  elseif code == 10 then
    local cr = type(item.compare_result) == "string" and item.compare_result or ""
    local fail_idx
    for i = 1, #cr do
      if cr:sub(i, i) ~= "1" then
        fail_idx = i
        break
      end
    end
    if fail_idx then
      add("")
      add("未通过的测试用例 #" .. fail_idx .. ":", "LeetResultErr")
      local cases = testcase_inputs(q, item)
      local input = cases[fail_idx]
      if input and input ~= "" then
        for _, l in ipairs(split_lines(input)) do
          add("  输入: " .. l, "LeetResultDim")
        end
      end
      local out = item.code_answer and item.code_answer[fail_idx]
      if is_nil(out) and type(item.code_output) == "table" then
        out = item.code_output[fail_idx]
      end
      if not is_nil(out) then
        for _, l in ipairs(split_lines(out)) do
          add("  输出: " .. l, "LeetResultErr")
        end
      end
      local exp = item.expected_code_answer and item.expected_code_answer[fail_idx]
      if is_nil(exp) and type(item.expected_output) == "table" then
        exp = item.expected_output[fail_idx]
      end
      if not is_nil(exp) then
        for _, l in ipairs(split_lines(exp)) do
          add("  期望: " .. l, "LeetResultOk")
        end
      end
      local so = item.std_output_list and item.std_output_list[fail_idx]
      if not is_nil(so) and str(so) ~= "" then
        for _, l in ipairs(split_lines(so)) do
          add("  标准输出: " .. l, "LeetResultDim")
        end
      end
    end
  elseif code == 15 then
    add("")
    for _, l in ipairs(split_lines(item.full_runtime_error or item.runtime_error)) do
      add(l, "LeetResultErr")
    end
    if not is_nil(item.last_testcase) and str(item.last_testcase) ~= "" then
      add("最后一个输入:", "LeetResultWarn")
      for _, l in ipairs(split_lines(item.last_testcase)) do
        add("  " .. l, "LeetResultDim")
      end
    end
    if not is_nil(item.std_output) and str(item.std_output) ~= "" then
      add("标准输出:", "LeetResultDim")
      for _, l in ipairs(split_lines(item.std_output)) do
        add("  " .. l, "LeetResultDim")
      end
    end
  elseif code == 12 or code == 13 or code == 14 then
    add("")
    if not is_nil(item.last_testcase) and str(item.last_testcase) ~= "" then
      add("最后一个输入:", "LeetResultWarn")
      for _, l in ipairs(split_lines(item.last_testcase)) do
        add("  " .. l, "LeetResultDim")
      end
    end
    local so = item.std_output
    if is_nil(so) and type(item.std_output_list) == "table" then
      so = item.std_output_list[#item.std_output_list]
    end
    if not is_nil(so) and str(so) ~= "" then
      add("标准输出:", "LeetResultDim")
      for _, l in ipairs(split_lines(so)) do
        add("  " .. l, "LeetResultDim")
      end
    end
  elseif code == 20 then
    add("")
    for _, l in ipairs(split_lines(item.full_compile_error or item.compile_error)) do
      add(l, "LeetResultErr")
    end
  else
    if not is_nil(item.status_msg) and item.status_msg ~= title then
      add(str(item.status_msg), "LeetResultWarn")
    end
    if type(item.full_runtime_error) == "string" and item.full_runtime_error ~= "" then
      for _, l in ipairs(split_lines(item.full_runtime_error)) do
        add(l, "LeetResultErr")
      end
    end
  end
  if #lines == 0 then
    add("无结果", "LeetResultDim")
  end
  return lines, hls
end

local function apply_highlights(buf, lines, hls)
  local ns = vim.api.nvim_create_namespace("arkvim_leetcode_result")
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for i, hl in pairs(hls or {}) do
    if lines[i] and hl then
      pcall(vim.api.nvim_buf_set_extmark, buf, ns, i - 1, 0, {
        end_row = i - 1,
        end_col = #lines[i],
        hl_group = hl,
      })
    end
  end
end

local function close_popup()
  local p = state.popup
  if p.win and vim.api.nvim_win_is_valid(p.win) then
    pcall(vim.api.nvim_win_close, p.win, true)
  end
  if p.buf and vim.api.nvim_buf_is_valid(p.buf) then
    pcall(vim.api.nvim_buf_delete, p.buf, { force = true })
  end
  local prev = p.prev_win
  state.popup = {}
  if prev and vim.api.nvim_win_is_valid(prev) then
    pcall(vim.api.nvim_set_current_win, prev)
  end
end

local function popup_anchor(q)
  local win = q and q.winid
  if not (win and vim.api.nvim_win_is_valid(win)) then
    win = vim.api.nvim_get_current_win()
  end
  local info = vim.fn.getwininfo(win)[1]
  if not info then
    return 0, 0, vim.o.columns, vim.o.lines
  end
  return math.max(0, info.winrow - 1), math.max(0, info.wincol - 1), info.width, info.height
end

local function show_result_popup(q, lines, hls)
  close_popup()
  local anchor_win = vim.api.nvim_get_current_win()
  local base_row, base_col, area_w, area_h = popup_anchor(q)
  local max_w = 0
  for _, l in ipairs(lines) do
    max_w = math.max(max_w, vim.fn.strdisplaywidth(l))
  end
  local width = math.min(math.max(max_w + 4, 42), math.max(20, vim.o.columns - 4))
  width = math.min(width, math.max(20, area_w - 2))
  local height = math.min(math.max(#lines + 2, 6), math.max(5, vim.o.lines - 4))
  height = math.min(height, math.max(5, area_h - 2))
  local row = base_row + math.max(0, math.floor((area_h - height - 2) / 2))
  local col = base_col + math.max(0, math.floor((area_w - width - 2) / 2))
  row = math.max(0, math.min(row, vim.o.lines - height - 2))
  col = math.max(0, math.min(col, vim.o.columns - width - 2))

  local buf = vim.api.nvim_create_buf(false, true)
  buf_set_opts(buf, {
    buftype = "nofile",
    bufhidden = "wipe",
    swapfile = false,
    modifiable = true,
    filetype = "leetcode_result",
  })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  pcall(vim.api.nvim_set_option_value, "modifiable", false, { buf = buf })
  apply_highlights(buf, lines, hls)

  local success = lines[1] and (lines[1]:find("") ~= nil or lines[1]:find("✔") ~= nil)
  local title = success and " 测试通过 " or " 测试结果 "
  local ok, win = pcall(vim.api.nvim_open_win, buf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = height,
    border = "rounded",
    style = "minimal",
    title = title,
    title_pos = "center",
    footer = " q 关闭 ",
    footer_pos = "center",
    zindex = 60,
  })
  if not ok or not win then
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    return
  end
  win_set_opts(win, {
    number = false,
    relativenumber = false,
    wrap = true,
    linebreak = true,
    cursorline = false,
    signcolumn = "no",
    foldcolumn = "0",
    winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder",
  })
  vim.keymap.set("n", "q", close_popup, { buffer = buf, silent = true, nowait = true, desc = "关闭结果弹窗" })
  vim.keymap.set("n", "<Esc>", close_popup, { buffer = buf, silent = true, nowait = true, desc = "关闭结果弹窗" })
  state.popup = { win = win, buf = buf, prev_win = anchor_win }
end

---------------------------------------------------------------------------
-- 测试面板
---------------------------------------------------------------------------

local function reset_lines(q)
  local lines = {}
  for i, case in ipairs(q.q.testcase_list or {}) do
    if i ~= 1 then
      lines[#lines + 1] = ""
    end
    for s in vim.gsplit(str(case), "\n", { trimempty = true }) do
      lines[#lines + 1] = s
    end
  end
  if #lines == 0 then
    lines = { "" }
  end
  return lines
end

local function panel_result_set(q, lines, hls)
  local p = state.panels[q]
  if not p or not (p.res_buf and vim.api.nvim_buf_is_valid(p.res_buf)) then
    return
  end
  pcall(vim.api.nvim_set_option_value, "modifiable", true, { buf = p.res_buf })
  vim.api.nvim_buf_set_lines(p.res_buf, 0, -1, false, lines)
  pcall(vim.api.nvim_set_option_value, "modifiable", false, { buf = p.res_buf })
  apply_highlights(p.res_buf, lines, hls)
  local win = p.res_win
  if win and vim.api.nvim_win_is_valid(win) then
    pcall(vim.api.nvim_win_set_cursor, win, { 1, 0 })
  end
end

local function panel_valid(q)
  local p = state.panels[q]
  if not p then
    return nil
  end
  if (p.tc_win and vim.api.nvim_win_is_valid(p.tc_win)) or (p.res_win and vim.api.nvim_win_is_valid(p.res_win)) then
    return p
  end
  state.panels[q] = nil
  return nil
end

local function close_panel(q)
  local p = panel_valid(q)
  if not p then
    return
  end
  state.panels[q] = nil
  for _, w in ipairs({ p.tc_win, p.res_win }) do
    if w and vim.api.nvim_win_is_valid(w) then
      pcall(vim.api.nvim_win_close, w, true)
    end
  end
  for _, b in ipairs({ p.tc_buf, p.res_buf }) do
    if b and vim.api.nvim_buf_is_valid(b) then
      pcall(vim.api.nvim_buf_delete, b, { force = true })
    end
  end
end

local function testcase_content(q)
  local p = panel_valid(q)
  if not p or not (p.tc_buf and vim.api.nvim_buf_is_valid(p.tc_buf)) then
    return nil
  end
  local lines = vim.api.nvim_buf_get_lines(p.tc_buf, 0, -1, false)
  local out = {}
  for _, l in ipairs(lines) do
    if l ~= "" then
      out[#out + 1] = l
    end
  end
  return table.concat(out, "\n")
end

local function reset_panel_testcases(q)
  local p = panel_valid(q)
  if not p or not (p.tc_buf and vim.api.nvim_buf_is_valid(p.tc_buf)) then
    return
  end
  local lines = reset_lines(q)
  pcall(vim.api.nvim_set_option_value, "modifiable", true, { buf = p.tc_buf })
  vim.api.nvim_buf_set_lines(p.tc_buf, 0, -1, false, lines)
  pcall(vim.api.nvim_set_option_value, "modifiable", true, { buf = p.tc_buf })
  panel_result_set(q, { "测试用例已重置", "" }, { "LeetResultDim", nil })
end

local function configure_panel_bufs(q, p)
  local tc_buf, res_buf = p.tc_buf, p.res_buf
  local function map(buf, mode, lhs, rhs, desc)
    vim.keymap.set(mode, lhs, rhs, { buffer = buf, silent = true, nowait = true, desc = desc })
  end
  for _, buf in ipairs({ tc_buf, res_buf }) do
    map(buf, "n", "q", function()
      close_panel(q)
    end, "关闭 LeetCode 测试面板")
  end
  map(tc_buf, "n", "<C-t>", function()
    M.run_question(q, false)
  end, "运行测试用例")
  map(tc_buf, "n", "<C-s>", function()
    M.run_question(q, true)
  end, "提交代码")
  map(tc_buf, "n", "<C-r>", function()
    reset_panel_testcases(q)
  end, "重置测试用例")
  map(tc_buf, "n", "<Tab>", function()
    focus_win(p.res_win)
  end, "切到输出结果")
  map(res_buf, "n", "<C-r>", function()
    if p.last_submit then
      M.run_question(q, true)
    else
      M.run_question(q, false)
    end
  end, "刷新/重新运行测试")
  map(res_buf, "n", "<Tab>", function()
    focus_win(p.tc_win)
  end, "切到测试用例")
  for _, buf in ipairs({ tc_buf, res_buf }) do
    map(buf, "n", "<S-h>", function()
      M.switch_right(q, -1)
    end, "上一个题目")
    map(buf, "n", "<S-l>", function()
      M.switch_right(q, 1)
    end, "下一个题目")
  end
end

local function open_panel(q)
  local p = panel_valid(q)
  if p then
    return p
  end
  local code_win = q.winid
  if not (code_win and vim.api.nvim_win_is_valid(code_win)) then
    vim.notify("当前没有打开的 LeetCode 题目", vim.log.levels.WARN, { title = "leetcode.nvim" })
    return nil
  end
  local right_width = vim.api.nvim_win_get_width(code_win)
  local code_height = vim.api.nvim_win_get_height(code_win)

  local tc_buf = vim.api.nvim_create_buf(false, true)
  buf_set_opts(tc_buf, {
    buftype = "nofile",
    bufhidden = "hide",
    swapfile = false,
    buflisted = false,
    modifiable = true,
    filetype = "leetcode_testcase",
  })
  vim.api.nvim_buf_set_lines(tc_buf, 0, -1, false, reset_lines(q))

  local res_buf = vim.api.nvim_create_buf(false, true)
  buf_set_opts(res_buf, {
    buftype = "nofile",
    bufhidden = "wipe",
    swapfile = false,
    buflisted = false,
    modifiable = true,
    filetype = "leetcode_result",
  })
  vim.api.nvim_buf_set_lines(res_buf, 0, -1, false, {
    "按 <C-t> 运行测试，<C-s> 提交代码",
    "左侧测试用例可直接用普通模式编辑",
    "q 关闭面板；<C-r> 在右侧重新运行/刷新",
  })
  pcall(vim.api.nvim_set_option_value, "modifiable", false, { buf = res_buf })

  -- 在右侧代码窗口下方分屏
  pcall(vim.api.nvim_set_current_win, code_win)
  vim.cmd("belowright split")
  local bottom = vim.api.nvim_get_current_win()
  local pheight = math.max(8, math.min(16, math.floor(code_height * 0.34)))
  pcall(vim.api.nvim_win_set_height, bottom, pheight)
  vim.api.nvim_win_set_buf(bottom, tc_buf)
  pcall(vim.cmd, "vsplit")
  local right = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(right, res_buf)
  local left = bottom
  local half = math.max(10, math.floor(right_width / 2))
  pcall(vim.api.nvim_win_set_width, left, half)
  pcall(vim.api.nvim_win_set_width, right, math.max(10, right_width - half))

  p = {
    q = q,
    code_win = code_win,
    tc_win = left,
    res_win = right,
    tc_buf = tc_buf,
    res_buf = res_buf,
    last_submit = nil,
  }
  state.panels[q] = p

  local base_wo = {
    number = false,
    relativenumber = false,
    signcolumn = "no",
    foldcolumn = "0",
    statuscolumn = "",
    list = false,
    spell = false,
    wrap = true,
    linebreak = true,
    colorcolumn = "",
    foldenable = false,
  }
  win_set_opts(left, vim.tbl_extend("force", {}, base_wo, {
    cursorline = true,
    winbar = "%#LeetCodePanelTitle# 🧪 测试用例 %=%#LeetCodePanelKey# <C-t> 测试  <C-s> 提交  <C-r> 重置  q 关闭 %*",
    winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder",
  }))
  win_set_opts(right, vim.tbl_extend("force", {}, base_wo, {
    cursorline = false,
    winbar = "%#LeetCodePanelTitle#  输出结果 %=%#LeetCodePanelKey# <C-r> 刷新测试  <Tab> 测试用例  q 关闭 %*",
    winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder",
  }))
  configure_panel_bufs(q, p)

  local last = state.last_results[q]
  if last then
    local lines, hls = format_result(last, q)
    panel_result_set(q, lines, hls)
  end

  pcall(vim.api.nvim_set_current_win, left)
  return p
end

local function toggle_panel(q)
  if panel_valid(q) then
    close_panel(q)
  else
    open_panel(q)
  end
end

local function has_code_section(q)
  local ok, range = pcall(function()
    return q:editor_section_range("code")
  end)
  -- 插件里 complete = start_i and end_i，成功时是数字行号而不是布尔 true
  return ok and range and range.complete and true or false
end

function M.run_question(q, submit)
  if not q then
    return
  end
  if not has_code_section(q) then
    vim.notify("代码缺少 @leet start / @leet end 标记，按 <leader>fr 重置代码为初始状态", vim.log.levels.WARN, { title = "leetcode.nvim" })
    return
  end
  local p = open_panel(q)
  if not p then
    return
  end
  p.last_submit = submit and true or false
  panel_result_set(q, {
    submit and " 正在提交..." or " 正在运行测试...",
  }, { "LeetResultInfo" })
  local Runner = require("leetcode.runner")
  Runner:init(q):run(submit)
end

function M.run_direct(q, submit)
  if not q then
    return
  end
  if not has_code_section(q) then
    vim.notify("代码缺少 @leet start / @leet end 标记，按 <leader>fr 重置代码为初始状态", vim.log.levels.WARN, { title = "leetcode.nvim" })
    return
  end
  vim.notify(submit and "正在提交..." or "正在运行测试...", vim.log.levels.INFO, { title = "leetcode.nvim" })
  local Runner = require("leetcode.runner")
  Runner:init(q):run(submit)
end

local function notify_result(q, item)
  state.last_results[q] = item
  local lines, hls = format_result(item, q)
  local p = panel_valid(q)
  if p then
    panel_result_set(q, lines, hls)
  end
  show_result_popup(q, lines, hls)
  if item._ and item._.submission then
    vim.defer_fn(function()
      if q and q.winid and vim.api.nvim_win_is_valid(q.winid) then
        refresh_records_after_submit(q)
      end
    end, 250)
  end
end


---------------------------------------------------------------------------
-- 左侧多页面：题目 / 多个题解 / 多个提交记录（每个左侧分屏窗口独立切换）
---------------------------------------------------------------------------

local function ensure_page_state(q)
  local pg = state.pages[q]
  if not pg or not pg.items then
    pg = { items = {}, active_by_win = {} }
    state.pages[q] = pg
  end
  pg.active_by_win = pg.active_by_win or {}
  local desc_buf = q and q.description and q.description.bufnr
  if desc_buf and vim.api.nvim_buf_is_valid(desc_buf) then
    local found
    for _, it in ipairs(pg.items) do
      if it.kind == "question" then
        found = it
        break
      end
    end
    if found then
      found.buf = desc_buf
      found.label = "题目"
    else
      table.insert(pg.items, 1, { kind = "question", buf = desc_buf, label = "题目" })
    end
  end
  return pg
end

local function is_left_buf(q, buf)
  local pg = state.pages[q]
  if not (pg and pg.items) then
    return false
  end
  for _, it in ipairs(pg.items) do
    if it.buf == buf then
      return true
    end
  end
  return false
end

local function left_windows(q)
  local pg = state.pages[q]
  local wins = {}
  if not (pg and pg.items) then
    return wins
  end
  local setbuf = {}
  for _, it in ipairs(pg.items) do
    if it.buf and vim.api.nvim_buf_is_valid(it.buf) then
      setbuf[it.buf] = true
    end
  end
  local tab = vim.api.nvim_get_current_tabpage()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_config(win).relative == "" then
      if setbuf[vim.api.nvim_win_get_buf(win)] then
        wins[#wins + 1] = win
      end
    end
  end
  return wins
end

local function preferred_left_win(q)
  local cur = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_is_valid(cur) and is_left_buf(q, vim.api.nvim_win_get_buf(cur)) then
    return cur
  end
  local wins = left_windows(q)
  if #wins > 0 then
    return wins[1]
  end
  if q and q.description and q.description.winid and vim.api.nvim_win_is_valid(q.description.winid) then
    return q.description.winid
  end
end

local function index_of_item(pg, item)
  for i, it in ipairs(pg.items) do
    if it == item then
      return i
    end
  end
end

local function active_item_for_win(q, win)
  local pg = ensure_page_state(q)
  if #pg.items == 0 then
    return nil, nil
  end
  if win and vim.api.nvim_win_is_valid(win) then
    local stored = pg.active_by_win[win]
    local idx = stored and index_of_item(pg, stored)
    if idx then
      return stored, idx
    end
    local buf = vim.api.nvim_win_get_buf(win)
    for i, it in ipairs(pg.items) do
      if it.buf == buf then
        pg.active_by_win[win] = it
        return it, i
      end
    end
  end
  local fallback = pg.items[1]
  if win then
    pg.active_by_win[win] = fallback
  end
  return fallback, 1
end

local function current_page(q)
  local win = preferred_left_win(q)
  local item = active_item_for_win(q, win)
  return item
end

update_page_winbar = function(q, target_win)
  local pg = state.pages[q]
  if not (pg and pg.items) then
    return
  end
  local wins = {}
  if target_win and vim.api.nvim_win_is_valid(target_win) then
    wins = { target_win }
  else
    wins = left_windows(q)
  end
  for _, win in ipairs(wins) do
    local active = active_item_for_win(q, win)
    local parts = {}
    for _, it in ipairs(pg.items) do
      local hl = it == active and "LeetCodeTabActive" or "LeetCodeTabInactive"
      parts[#parts + 1] = "%#" .. hl .. "# " .. (it.label or "页面") .. " × %*"
    end
    local bar = " " .. table.concat(parts, " ")
    pcall(vim.api.nvim_set_option_value, "winbar", bar, { win = win })
  end
end

local function show_page_index(q, idx, target_win)
  local pg = ensure_page_state(q)
  if #pg.items == 0 then
    return
  end
  idx = math.max(1, math.min(idx, #pg.items))
  local item = pg.items[idx]
  local win = target_win
  if not (win and vim.api.nvim_win_is_valid(win)) then
    win = preferred_left_win(q)
  end
  if not (win and vim.api.nvim_win_is_valid(win)) then
    return
  end
  pcall(vim.api.nvim_set_option_value, "winfixbuf", false, { win = win })
  pcall(vim.api.nvim_win_set_buf, win, item.buf)
  pcall(vim.api.nvim_set_option_value, "winfixbuf", true, { win = win })
  pg.active_by_win[win] = item
  if item.kind == "question" then
    vim.schedule(function()
      place_description_images(item.buf)
    end)
  else
    vim.schedule(schedule_all_images)
  end
  update_page_winbar(q, win)
end

local function next_page_label(pg, kind, base)
  local n = 0
  for _, it in ipairs(pg.items) do
    if it.kind == kind then
      n = n + 1
    end
  end
  return base .. (n + 1)
end

local function create_markdown_page(q, kind, label, title, lines, meta, target_win)
  local pg = ensure_page_state(q)
  local buf = vim.api.nvim_create_buf(false, true)
  buf_set_opts(buf, {
    buftype = "nofile",
    bufhidden = "hide",
    swapfile = false,
    buflisted = false,
    modifiable = true,
  })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  pcall(vim.api.nvim_set_option_value, "modifiable", false, { buf = buf })
  pcall(function()
    require("lazy").load({ plugins = { "render-markdown.nvim" } })
  end)
  pcall(vim.api.nvim_set_option_value, "filetype", "markdown", { buf = buf })
  pcall(vim.api.nvim_set_option_value, "modified", false, { buf = buf })
  local item = { kind = kind, buf = buf, label = label, title = title }
  if meta then
    for k, v in pairs(meta) do
      item[k] = v
    end
  end
  table.insert(pg.items, item)
  buffer_keymaps(buf, q)
  show_page_index(q, #pg.items, target_win)
  update_page_winbar(q)
  pcall(function()
    require("arkvim.markdown_render").enable_buf(buf)
  end)
  return item
end

local function disp_width(s)
  return vim.fn.strdisplaywidth(s)
end

local function pad_cell(s, width)
  s = str(s)
  local w = disp_width(s)
  if w > width then
    local out = s
    while disp_width(out) > width - 1 and #out > 0 do
      out = vim.fn.strcharpart(out, 0, math.max(0, vim.fn.strchars(out) - 1))
    end
    s = out .. "…"
    w = disp_width(s)
  end
  return s .. string.rep(" ", math.max(0, width - w))
end

local function create_records_page(q, label, title, lines, segments, target_win)
  local pg = ensure_page_state(q)
  local buf = vim.api.nvim_create_buf(false, true)
  buf_set_opts(buf, {
    buftype = "nofile",
    bufhidden = "hide",
    swapfile = false,
    buflisted = false,
    modifiable = true,
  })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  pcall(vim.api.nvim_set_option_value, "modifiable", false, { buf = buf })
  pcall(vim.api.nvim_set_option_value, "filetype", "leetcode_records", { buf = buf })
  pcall(vim.api.nvim_set_option_value, "modified", false, { buf = buf })
  local item = { kind = "records", buf = buf, label = label, title = title }
  table.insert(pg.items, item)
  buffer_keymaps(buf, q)
  show_page_index(q, #pg.items, target_win)
  update_page_winbar(q)
  local ns = vim.api.nvim_create_namespace("arkvim_leetcode_records")
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, seg in ipairs(segments or {}) do
    if seg.row and seg.text and seg.hl then
      pcall(vim.api.nvim_buf_set_extmark, buf, ns, seg.row, seg.col or 0, {
        end_row = seg.row,
        end_col = (seg.col or 0) + #seg.text,
        hl_group = seg.hl,
      })
    end
  end
  return item
end

local function delete_page_item(q, idx)
  local pg = ensure_page_state(q)
  local item = pg.items[idx]
  if not item or item.kind == "question" then
    return
  end
  local affected = {}
  local setbuf = {}
  for _, it in ipairs(pg.items) do
    setbuf[it.buf] = true
  end
  local tab = vim.api.nvim_get_current_tabpage()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == item.buf then
      affected[#affected + 1] = win
    end
  end
  local new_item = pg.items[idx - 1] or pg.items[idx + 1] or pg.items[1]
  table.remove(pg.items, idx)
  local new_idx = index_of_item(pg, new_item) or 1
  -- 清理所有窗口对旧 item 的引用
  for win, active in pairs(pg.active_by_win) do
    if active == item or not index_of_item(pg, active) then
      pg.active_by_win[win] = pg.items[new_idx]
    end
  end
  for _, win in ipairs(affected) do
    if vim.api.nvim_win_is_valid(win) then
      show_page_index(q, new_idx, win)
    end
  end
  if item.buf and vim.api.nvim_buf_is_valid(item.buf) then
    pcall(vim.api.nvim_buf_delete, item.buf, { force = true })
  end
  update_page_winbar(q)
  vim.notify("已删除页面: " .. (item.label or item.title or "页面"), vim.log.levels.INFO, { title = "leetcode.nvim" })
end

local function exit_question_page(q)
  close_popup()
  close_panel(q)
  local win = q and q.winid
  if not (win and vim.api.nvim_win_is_valid(win)) then
    return
  end
  local tabp = vim.api.nvim_win_get_tabpage(win)
  if tabp ~= vim.api.nvim_get_current_tabpage() then
    pcall(vim.api.nvim_set_current_tabpage, tabp)
  end
  if vim.fn.tabpagenr("$") > 1 then
    pcall(vim.cmd, "tabclose")
  else
    local ok, leet = pcall(require, "leetcode")
    if ok then
      pcall(leet.stop)
    end
  end
end

local function delete_current_page(q)
  local cur = vim.api.nvim_get_current_buf()
  local pg = ensure_page_state(q)
  for i, it in ipairs(pg.items) do
    if it.buf == cur and it.kind ~= "question" then
      delete_page_item(q, i)
      return
    end
  end
  exit_question_page(q)
end

local function build_solution_lines(title, author, content)
  local lines = {}
  lines[#lines + 1] = "# " .. str(title)
  lines[#lines + 1] = ""
  lines[#lines + 1] = "> 来源: leetcode.cn · 作者: " .. str(author ~= "" and author or "anonymous")
  lines[#lines + 1] = "> <S-h>/<S-l> 切换本窗口页面 · <leader>fq 继续打开题解 · <leader>fs 提交记录 · <leader>bd 删除本页"
  lines[#lines + 1] = ""
  for _, l in ipairs(split_lines(content or "")) do
    lines[#lines + 1] = l
  end
  return lines
end

local function open_solution_article(q, node, target_win)
  local pg = ensure_page_state(q)
  target_win = target_win or preferred_left_win(q)
  for i, it in ipairs(pg.items) do
    if it.kind == "solution" and it.slug == node.slug then
      show_page_index(q, i, target_win)
      return
    end
  end
  local utils = require("leetcode.api.utils")
  local query = [[
    query solutionArticle($slug: String) {
      solutionArticle(slug: $slug, orderBy: DEFAULT) {
        title
        content
      }
    }
  ]]
  local res, err = utils.query(query, { slug = node.slug })
  if err or not res or not res.data then
    vim.notify("获取题解失败: " .. tostring(err and err.msg or "unknown"), vim.log.levels.WARN, { title = "leetcode.nvim" })
    return
  end
  local art = res.data.solutionArticle
  if art == nil or art == vim.NIL then
    vim.notify("题解内容为空", vim.log.levels.WARN, { title = "leetcode.nvim" })
    return
  end
  local title = art.title or node.title or "题解"
  local author = node.author or ""
  local lines = build_solution_lines(title, author, art.content or "")
  local label = next_page_label(pg, "solution", "题解")
  create_markdown_page(q, "solution", label, title, lines, { slug = node.slug, author = author }, target_win)
  vim.notify("已打开题解: " .. str(title), vim.log.levels.INFO, { title = "leetcode.nvim" })
end

local function refresh_solution_item(q, item)
  if not (item and item.slug) then
    return
  end
  local utils = require("leetcode.api.utils")
  vim.notify("正在刷新题解...", vim.log.levels.INFO, { title = "leetcode.nvim" })
  local res, err = utils.query([[query solutionArticle($slug: String) { solutionArticle(slug: $slug, orderBy: DEFAULT) { title content } }]], { slug = item.slug })
  if err or not res or not res.data or res.data.solutionArticle == nil or res.data.solutionArticle == vim.NIL then
    vim.notify("刷新题解失败: " .. tostring(err and err.msg or "unknown"), vim.log.levels.WARN, { title = "leetcode.nvim" })
    return
  end
  local art = res.data.solutionArticle
  local title = art.title or item.title or "题解"
  local lines = build_solution_lines(title, item.author or "", art.content or "")
  if item.buf and vim.api.nvim_buf_is_valid(item.buf) then
    pcall(vim.api.nvim_set_option_value, "modifiable", true, { buf = item.buf })
    vim.api.nvim_buf_set_lines(item.buf, 0, -1, false, lines)
    pcall(vim.api.nvim_set_option_value, "modifiable", false, { buf = item.buf })
    pcall(vim.api.nvim_set_option_value, "modified", false, { buf = item.buf })
    item.title = title
    pcall(function()
      require("arkvim.markdown_render").enable_buf(item.buf)
    end)
  end
  vim.notify("题解已刷新", vim.log.levels.INFO, { title = "leetcode.nvim" })
end

local function open_solution_picker(q)
  local utils = require("leetcode.api.utils")
  local target_win = preferred_left_win(q)
  vim.notify("正在获取题解列表...", vim.log.levels.INFO, { title = "leetcode.nvim" })
  local query = [[
    query questionSolutionArticles($questionSlug: String!, $skip: Int, $first: Int, $orderBy: SolutionArticleOrderBy) {
      questionSolutionArticles(questionSlug: $questionSlug, skip: $skip, first: $first, orderBy: $orderBy) {
        totalNum
        edges {
          node {
            slug
            title
            author { username }
          }
        }
      }
    }
  ]]
  local res, err = utils.query(query, {
    questionSlug = q.q.title_slug,
    skip = 0,
    first = 20,
    orderBy = "DEFAULT",
  })
  if err or not res or not res.data then
    vim.notify("获取题解列表失败: " .. tostring(err and err.msg or "unknown"), vim.log.levels.WARN, { title = "leetcode.nvim" })
    return
  end
  local box = res.data.questionSolutionArticles
  local edges = box and box.edges or {}
  if #edges == 0 then
    vim.notify("这道题暂时没有题解", vim.log.levels.WARN, { title = "leetcode.nvim" })
    return
  end
  local items = {}
  for _, edge in ipairs(edges) do
    local n = edge.node
    items[#items + 1] = {
      text = n.title or n.slug,
      item = {
        slug = n.slug,
        title = n.title,
        author = (n.author and n.author.username) or "",
      },
    }
  end
  require("snacks.picker").pick({
    items = items,
    title = "选择题解",
    format = function(item)
      local v = item.item
      return {
        { v.title or v.slug or "" },
        { "  · " .. (v.author ~= "" and v.author or "anonymous"), "Comment" },
      }
    end,
    layout = {
      preset = "select",
      preview = false,
      layout = { height = 16, width = 100 },
    },
    actions = {
      confirm = function(p, item)
        p:close()
        vim.schedule(function()
          open_solution_article(q, item.item, target_win)
        end)
      end,
    },
  })
end

local function fetch_all_submissions(q, max_count)
  max_count = max_count or 100
  local utils = require("leetcode.api.utils")
  local query = [[
    query submissionList($offset: Int!, $limit: Int!, $lastKey: String, $questionSlug: String!) {
      submissionList(offset: $offset, limit: $limit, lastKey: $lastKey, questionSlug: $questionSlug) {
        lastKey
        hasNext
        submissions {
          id
          title
          status
          statusDisplay
          lang
          langName: langVerboseName
          runtime
          memory
          timestamp
          url
          isPending
          frontendId
        }
      }
    }
  ]]
  local all = {}
  local offset = 0
  local lastKey = ""
  local hasNext = true
  local truncated = false
  local pages = 0
  while hasNext do
    pages = pages + 1
    if pages > 10 or #all >= max_count then
      truncated = true
      break
    end
    local res, err = utils.query(query, {
      offset = offset,
      limit = 20,
      lastKey = lastKey,
      questionSlug = q.q.title_slug,
    })
    if err or not res or not res.data then
      return nil, err and err.msg or "获取提交记录失败"
    end
    local box = res.data.submissionList
    if box == nil or box == vim.NIL then
      return {}
    end
    for _, s in ipairs(box.submissions or {}) do
      all[#all + 1] = s
    end
    offset = #all
    hasNext = box.hasNext == true
    lastKey = box.lastKey
    if is_nil(lastKey) then
      break
    end
  end
  return all, nil, truncated
end

local function build_records_render(q, subs, truncated)
  local total = #subs
  local ac = 0
  for _, s in ipairs(subs) do
    if s.status == "AC" or s.statusDisplay == "Accepted" then
      ac = ac + 1
    end
  end
  local rate = total > 0 and (ac * 100.0 / total) or 0

  local utils = require("leetcode.utils")
  local qtitle = utils.translate(q.q.title, q.q.translated_title)
  local lines = {}
  local segments = {}
  local function add_line(parts, whole_hl)
    local row = #lines
    local line = ""
    if type(parts) == "string" then
      lines[#lines + 1] = parts
      if whole_hl then
        segments[#segments + 1] = { row = row, col = 0, text = parts, hl = whole_hl }
      end
      return
    end
    for _, seg in ipairs(parts) do
      local text = str(seg[1])
      if seg[2] then
        segments[#segments + 1] = { row = row, col = #line, text = text, hl = seg[2] }
      end
      line = line .. text
    end
    lines[#lines + 1] = line
  end

  add_line({
    { "提交记录", "LeetCodeRecordsTitle" },
    { "  ·  " .. str(q.q.frontend_id) .. ". " .. str(qtitle), "LeetCodeRecordsDim" },
  })
  local rate_hl = rate >= 50 and "LeetCodeRecordsRateOk" or (rate >= 20 and "LeetCodeRecordsRateWarn" or "LeetCodeRecordsRateErr")
  add_line({
    { "成功率 ", "LeetCodeRecordsDim" },
    { ("%.1f%%"):format(rate), rate_hl },
    { ("   (%d/%d)"):format(ac, total), "LeetCodeRecordsDim" },
    { truncated and ("   仅统计最近 " .. total .. " 次提交") or "", "LeetCodeRecordsDim" },
  })
  add_line("")

  local widths = { 4, 18, 20, 12, 10, 10 }
  local header = {
    { pad_cell("#", widths[1]), "LeetCodeRecordsHeader" },
    { pad_cell("时间", widths[2]), "LeetCodeRecordsHeader" },
    { pad_cell("状态", widths[3]), "LeetCodeRecordsHeader" },
    { pad_cell("语言", widths[4]), "LeetCodeRecordsHeader" },
    { pad_cell("用时", widths[5]), "LeetCodeRecordsHeader" },
    { pad_cell("内存", widths[6]), "LeetCodeRecordsHeader" },
  }
  add_line(header)
  local total_w = 4 + 18 + 20 + 12 + 10 + 10
  add_line(string.rep("─", total_w), "LeetCodeRecordsBorder")

  for i, s in ipairs(subs) do
    local ok = s.status == "AC" or s.statusDisplay == "Accepted"
    local pending = s.isPending and s.isPending ~= "Not Pending"
    local ts = tonumber(s.timestamp)
    local time = ts and os.date("%Y-%m-%d %H:%M", ts) or "-"
    local status_text = str(s.statusDisplay or s.status or "-")
    if pending then
      status_text = "判题中"
    end
    local icon = pending and "" or (ok and "" or "")
    local status_hl = pending and "LeetCodeRecordsDim" or (ok and "LeetCodeRecordsRateOk" or "LeetCodeRecordsRateErr")
    add_line({
      { pad_cell(i, widths[1]), "LeetCodeRecordsDim" },
      { pad_cell(time, widths[2]), "LeetCodeRecordsDim" },
      { pad_cell(icon .. " " .. status_text, widths[3]), status_hl },
      { pad_cell(s.langName or s.lang or "-", widths[4]), "LeetCodeRecordsDim" },
      { pad_cell(s.runtime or "-", widths[5]), "LeetCodeRecordsInfo" },
      { pad_cell(s.memory or "-", widths[6]), "LeetCodeRecordsInfo" },
    })
  end
  if total == 0 then
    add_line("")
    add_line({ { "暂无提交记录", "LeetCodeRecordsDim" } })
  end
  return lines, segments, rate, ac, total
end

local function apply_records_to_buf(buf, lines, segments)
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return
  end
  pcall(vim.api.nvim_set_option_value, "modifiable", true, { buf = buf })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  pcall(vim.api.nvim_set_option_value, "modifiable", false, { buf = buf })
  pcall(vim.api.nvim_set_option_value, "modified", false, { buf = buf })
  local ns = vim.api.nvim_create_namespace("arkvim_leetcode_records")
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, seg in ipairs(segments or {}) do
    if seg.row and seg.text and seg.hl then
      pcall(vim.api.nvim_buf_set_extmark, buf, ns, seg.row, seg.col or 0, {
        end_row = seg.row,
        end_col = (seg.col or 0) + #seg.text,
        hl_group = seg.hl,
      })
    end
  end
end

local function refresh_records_item(q, item)
  if not (item and item.buf and vim.api.nvim_buf_is_valid(item.buf)) then
    return
  end
  vim.notify("正在刷新提交记录...", vim.log.levels.INFO, { title = "leetcode.nvim" })
  local subs, err, truncated = fetch_all_submissions(q, 100)
  if subs == nil then
    vim.notify("刷新提交记录失败: " .. tostring(err or "unknown"), vim.log.levels.WARN, { title = "leetcode.nvim" })
    return
  end
  local lines, segments = build_records_render(q, subs, truncated)
  apply_records_to_buf(item.buf, lines, segments)
  vim.notify("提交记录已刷新", vim.log.levels.INFO, { title = "leetcode.nvim" })
end

local function open_submissions_page(q)
  local target_win = preferred_left_win(q)
  vim.notify("正在获取提交记录...", vim.log.levels.INFO, { title = "leetcode.nvim" })
  local subs, err, truncated = fetch_all_submissions(q, 100)
  if subs == nil then
    vim.notify("获取提交记录失败: " .. tostring(err or "unknown"), vim.log.levels.WARN, { title = "leetcode.nvim" })
    return
  end
  local lines, segments, rate, ac, total = build_records_render(q, subs, truncated)
  local pg = ensure_page_state(q)
  local label = next_page_label(pg, "records", "记录")
  create_records_page(q, label, "提交记录", lines, segments, target_win)
  vim.notify(("已打开提交记录（成功率 %.1f%%，%d/%d）"):format(rate, ac, total), vim.log.levels.INFO, { title = "leetcode.nvim" })
end

refresh_records_after_submit = function(q)
  local pg = state.pages[q]
  local targets = {}
  if pg and pg.items then
    for _, it in ipairs(pg.items) do
      if it.kind == "records" then
        targets[#targets + 1] = it
      end
    end
  end
  if #targets > 0 then
    for _, it in ipairs(targets) do
      refresh_records_item(q, it)
    end
  else
    open_submissions_page(q)
  end
end

function M.open_solution_article(q, node, target_win)
  return open_solution_article(q, node, target_win)
end

function M.open_solution(q)
  q = q or current_question()
  if not q then
    return
  end
  open_solution_picker(q)
end

function M.open_submissions(q)
  q = q or current_question()
  if not q then
    return
  end
  open_submissions_page(q)
end

function M.switch_left(q, dir)
  q = q or current_question()
  if not q then
    return
  end
  local pg = ensure_page_state(q)
  local n = #pg.items
  if n <= 1 then
    return
  end
  local target_win = vim.api.nvim_get_current_win()
  if not (vim.api.nvim_win_is_valid(target_win) and is_left_buf(q, vim.api.nvim_win_get_buf(target_win))) then
    target_win = preferred_left_win(q)
  end
  if not (target_win and vim.api.nvim_win_is_valid(target_win)) then
    return
  end
  local _, idx = active_item_for_win(q, target_win)
  idx = idx or 1
  local next_idx = ((idx - 1 + dir) % n) + 1
  if next_idx ~= idx then
    show_page_index(q, next_idx, target_win)
  end
end

function M.switch_right(q, dir)
  q = q or current_question()
  if not q then
    return
  end
  local utils = require("leetcode.utils")
  local tabs = utils.question_tabs()
  if #tabs <= 1 then
    return
  end
  table.sort(tabs, function(a, b)
    return vim.api.nvim_tabpage_get_number(a.tabpage) < vim.api.nvim_tabpage_get_number(b.tabpage)
  end)
  local cur_tab = q.winid and vim.api.nvim_win_is_valid(q.winid) and vim.api.nvim_win_get_tabpage(q.winid) or vim.api.nvim_get_current_tabpage()
  local cur_idx = 1
  for i, t in ipairs(tabs) do
    if t.tabpage == cur_tab or t.question == q then
      cur_idx = i
      break
    end
  end
  local target_idx = ((cur_idx - 1 + dir) % #tabs) + 1
  local target = tabs[target_idx]
  if not target or not target.question then
    return
  end
  local newq = target.question
  local old_panel_open = panel_valid(q) ~= nil
  pcall(vim.api.nvim_set_current_tabpage, target.tabpage)
  if not (newq.winid and vim.api.nvim_win_is_valid(newq.winid)) then
    return
  end
  if old_panel_open and not panel_valid(newq) then
    open_panel(newq)
  end
  focus_win(newq.winid)
  M.update_winbar(newq)
  update_page_winbar(newq)
  vim.notify("当前题目: " .. str(newq.q.frontend_id) .. ". " .. str(newq.q.translated_title or newq.q.title), vim.log.levels.INFO, { title = "leetcode.nvim" })
end

function M.switch_page(q, page)
  q = q or current_question()
  if not q then
    return
  end
  local pg = ensure_page_state(q)
  local win = preferred_left_win(q)
  if page == "question" or page == 1 then
    show_page_index(q, 1, win)
    return
  end
  if type(page) == "number" then
    show_page_index(q, page, win)
  elseif type(page) == "string" then
    for i, it in ipairs(pg.items) do
      if it.kind == page then
        show_page_index(q, i, win)
        return
      end
    end
  end
end

function M.is_leetcode_buffer(buf)
  if not buf or buf == 0 then
    buf = vim.api.nvim_get_current_buf()
  end
  local ft = vim.bo[buf].filetype
  if ft == "leetcode.nvim" or ft == "leetcode_testcase" or ft == "leetcode_result" or ft == "leetcode_records" then
    return true
  end
  for _, q in ipairs(current_questions()) do
    if q.bufnr == buf or (q.description and q.description.bufnr == buf) then
      return true
    end
    local p = state.panels[q]
    if p and (p.tc_buf == buf or p.res_buf == buf) then
      return true
    end
    local pg = state.pages[q]
    if pg and pg.items then
      for _, it in ipairs(pg.items) do
        if it.buf == buf then
          return true
        end
      end
    end
  end
  if _Lc_state and _Lc_state.menu and _Lc_state.menu.bufnr == buf then
    return true
  end
  local ok, cfg = pcall(require, "leetcode.config")
  if ok and cfg.storage and cfg.storage.home then
    local okp, root = pcall(function()
      return cfg.storage.home:absolute()
    end)
    if not okp then
      root = tostring(cfg.storage.home)
    end
    local name = vim.api.nvim_buf_get_name(buf)
    if name ~= "" and root and root ~= "" and vim.startswith(name, root) then
      return true
    end
  end
  return false
end

---------------------------------------------------------------------------
-- 题目增强入口
---------------------------------------------------------------------------

local function format_code_buffer(buf)
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then return false end
  pcall(function() require("lazy").load({ plugins = { "conform.nvim" } }) end)
  local ok, conform = pcall(require, "conform")
  if ok and type(conform.format) == "function" then
    local done = pcall(conform.format, {
      bufnr = buf,
      async = false,
      timeout_ms = 3000,
      lsp_format = "fallback",
    })
    if done then return true end
  end
  if type(LazyVim) == "table" and LazyVim.format then
    return pcall(LazyVim.format, { force = true, buf = buf })
  end
  return false
end

buffer_keymaps = function(buf, q)
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return
  end
  local function map(lhs, rhs, desc)
    vim.keymap.set("n", lhs, rhs, { buffer = buf, silent = true, nowait = true, desc = desc })
  end
  local function refresh_context()
    if buf == q.bufnr then
      M.reset_code(q)
      return
    end
    local pg = state.pages[q]
    if pg and pg.items then
      for _, it in ipairs(pg.items) do
        if it.buf == buf then
          M.refresh_page(q, it)
          return
        end
      end
    end
    M.refresh(q)
  end
  map("<leader>ft", function()
    toggle_panel(q)
  end, "打开/关闭 LeetCode 测试面板")
  map("<leader>fl", function()
    M.choose_language(q)
  end, "切换 LeetCode 语言")
  map("<leader>fr", refresh_context, "代码区重置代码 / 左侧刷新当前页面")
  map("<leader>fx", function()
    M.run_direct(q, false)
  end, "运行测试（不打开终端）")
  map("<leader>fc", function()
    M.run_direct(q, true)
  end, "提交代码（不打开终端）")
  map("<leader>fT", function()
    M.timer_menu()
  end, "LeetCode 计时器")
  map("<leader>fk", function()
    M.show_last_result(q)
  end, "查看上次 LeetCode 结果")
  map("<leader>fm", function()
    require("arkvim.markdown_render").toggle()
  end, "Markdown 渲染开关")
  map("<leader>fq", function()
    M.open_solution(q)
  end, "打开题解（可开多个）")
  map("<leader>fs", function()
    M.open_submissions(q)
  end, "查看提交记录（可开多个）")
  map("<leader>ff", function()
    local ok, cmd = pcall(require, "leetcode.command")
    if ok then
      cmd.problems()
    end
  end, "搜索 LeetCode 题目")
  map("<leader>bd", function()
    delete_current_page(q)
  end, "删除当前页面")
  map("<leader>cf", function()
    local target = (q and q.bufnr) or buf
    if target and vim.api.nvim_buf_is_valid(target) then
      format_code_buffer(target)
    end
  end, "格式化 LeetCode 代码")
  map("<leader>?", function()
    local ok, wk = pcall(require, "which-key")
    if ok then
      wk.show({ global = false })
    end
  end, "LeetCode 快捷键提示")
  map("<leader>-", function()
    vim.cmd("belowright split")
  end, "水平分屏")
  map("<leader>|", function()
    vim.cmd("belowright vsplit")
  end, "垂直分屏")
  local function switch_side(dir)
    local cur = vim.api.nvim_get_current_buf()
    local pg = state.pages[q]
    if pg and pg.items then
      for _, it in ipairs(pg.items) do
        if it.buf == cur then
          -- 光标在左侧（题目/题解/提交记录页）：切换同一题目的左侧页面
          M.switch_left(q, dir)
          return
        end
      end
    end
    -- 光标在右侧编码区：切换题目
    M.switch_right(q, dir)
  end
  map("<S-h>", function()
    switch_side(-1)
  end, "左侧切换页面 / 右侧切换上一题")
  map("<S-l>", function()
    switch_side(1)
  end, "左侧切换页面 / 右侧切换下一题")
  -- which-key 分组：LeetCode 缓冲区只显示自己的 space 菜单
  if not vim.b[buf].arkvim_leet_wk_groups then
    local ok, wk = pcall(require, "which-key")
    if ok then
      vim.b[buf].arkvim_leet_wk_groups = true
      pcall(function()
        wk.add({
          { "<leader>f", group = "leetcode", buffer = buf },
          { "<leader>b", group = "leetcode页面", buffer = buf },
          { "<leader>c", group = "leetcode代码", buffer = buf },
        })
      end)
    end
  end
  -- buffer 是之后动态创建/绑定 keymap 的，强制刷新 which-key 的缓存和 <Space> trigger，
  -- 否则在题面/题解页按 space 不会有任何反应。
  local function refresh_wk(attempt)
    if not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    local ok_buf, Buf = pcall(require, "which-key.buf")
    if ok_buf then
      local ok = pcall(Buf.get, { buf = buf, mode = "n", update = true })
      if ok then
        return
      end
    end
    -- which-key 刚启动时 setup 是异步的，失败就稍后重试
    if (attempt or 0) < 12 then
      vim.defer_fn(function()
        refresh_wk((attempt or 0) + 1)
      end, 350)
    end
  end
  vim.schedule(function()
    refresh_wk(0)
  end)
end

function M.save_code(q)
  q = q or current_question()
  if not q then
    return
  end
  local buf = q.bufnr
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    vim.notify("没有可保存的代码 buffer", vim.log.levels.WARN, { title = "leetcode.nvim" })
    return
  end
  local name = vim.api.nvim_buf_get_name(buf)
  local ok, err = pcall(function()
    vim.api.nvim_buf_call(buf, function()
      vim.cmd("silent write")
    end)
  end)
  if ok then
    vim.notify("已保存代码: " .. vim.fn.fnamemodify(name, ":t"), vim.log.levels.INFO, { title = "leetcode.nvim" })
  else
    vim.notify("保存代码失败: " .. tostring(err), vim.log.levels.WARN, { title = "leetcode.nvim" })
  end
end

function M.attach_code_buffer(buf, q)
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return
  end
  buffer_keymaps(buf, q)
  local lang = q.lang
  local ok, utils = pcall(require, "leetcode.utils")
  if ok then
    local ok2, l = pcall(utils.get_lang, lang)
    if ok2 and l and l.ft then
      local cur = vim.api.nvim_get_option_value("filetype", { buf = buf })
      if cur == "" or cur == "leetcode.nvim" then
        pcall(vim.api.nvim_set_option_value, "filetype", l.ft, { buf = buf })
      end
    end
  end
  if not vim.b[buf].arkvim_leet_format_hook then
    vim.b[buf].arkvim_leet_format_hook = true
    vim.api.nvim_create_autocmd("BufWritePre", {
      group = vim.api.nvim_create_augroup("arkvim_leet_format_" .. buf, { clear = true }),
      buffer = buf,
      callback = function()
        format_code_buffer(buf)
      end,
    })
  end
  M.update_winbar(q)
  if update_page_winbar then
    update_page_winbar(q)
  end
end

function M.choose_language(q)
  if not q then
    return
  end
  local picker = require("leetcode.picker")
  picker.language(q, function(slug)
    q:change_lang(slug)
    vim.schedule(function()
      M.attach_code_buffer(q.bufnr, q)
      M.update_winbar(q)
      local ok, utils = pcall(require, "leetcode.utils")
      local name = slug
      if ok then
        local ok2, l = pcall(utils.get_lang, slug)
        if ok2 and l then
          name = l.lang
        end
      end
      vim.notify("已切换语言: " .. name, vim.log.levels.INFO, { title = "leetcode.nvim" })
    end)
  end)
end

function M.refresh_page(q, item)
  if not (q and item) then
    return
  end
  if item.kind == "question" then
    M.refresh(q)
  elseif item.kind == "solution" then
    refresh_solution_item(q, item)
  elseif item.kind == "records" then
    refresh_records_item(q, item)
  end
end

function M.reset_code(q)
  q = q or current_question()
  if not q then
    return
  end
  local buf = q.bufnr
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return
  end
  local ok, err = pcall(function()
    q:editor_reset()
    vim.api.nvim_buf_call(buf, function()
      vim.cmd("silent write")
    end)
  end)
  if ok then
    pcall(vim.api.nvim_set_option_value, "modified", false, { buf = buf })
    M.attach_code_buffer(buf, q)
    vim.notify("已重置代码为初始状态并保存", vim.log.levels.INFO, { title = "leetcode.nvim" })
  else
    vim.notify("重置代码失败: " .. tostring(err), vim.log.levels.WARN, { title = "leetcode.nvim" })
  end
end

function M.refresh(q)
  if not q then
    return
  end
  local api_question = require("leetcode.api.question")
  vim.notify("正在刷新题目...", vim.log.levels.INFO, { title = "leetcode.nvim" })
  local fresh = api_question.by_title_slug(q.q.title_slug)
  if not fresh then
    vim.notify("刷新题目失败", vim.log.levels.WARN, { title = "leetcode.nvim" })
    return
  end
  q.q = fresh
  if q.cache then
    q.cache.title = fresh.title
    if not is_nil(fresh.translated_title) then
      q.cache.title_cn = fresh.translated_title
    end
  end
  if q.description and q.description.bufnr then
    q.description:populate()
    q.description:draw()
  end
  M.attach_code_buffer(q.bufnr, q)
  M.update_winbar(q)
  if update_page_winbar then
    update_page_winbar(q)
  end
  vim.notify("题目已刷新", vim.log.levels.INFO, { title = "leetcode.nvim" })
end

function M.show_last_result(q)
  local item = state.last_results[q or current_question()]
  if not item then
    vim.notify("还没有测试/提交结果，先按 <leader>ft 打开面板运行测试", vim.log.levels.WARN, { title = "leetcode.nvim" })
    return
  end
  local lines, hls = format_result(item, q or current_question())
  show_result_popup(q or current_question(), lines, hls)
end

function M.on_question(q)
  if not q then
    return
  end
  wrap_description(q)
  if not q._arkvim_extra_hooked then
    q._arkvim_extra_hooked = true

    -- 测试用例 content 优先读面板 buffer
    local testcase = q.console and q.console.testcase
    if testcase and not testcase._arkvim_content_wrapped then
      testcase._arkvim_content_wrapped = true
      local orig_content = testcase.content
      testcase.content = function(self, ...)
        local content = testcase_content(q)
        if content ~= nil then
          return content
        end
        local ret = orig_content(self, ...)
        if ret ~= nil and ret ~= "" then
          return ret
        end
        local lines = {}
        for _, case in ipairs(q.q.testcase_list or {}) do
          for s in vim.gsplit(str(case), "\n", { trimempty = true }) do
            if s ~= "" then
              lines[#lines + 1] = s
            end
          end
        end
        return table.concat(lines, "\n")
      end
    end

    -- 拦截结果：更新面板/弹窗，同时保留插件原有状态逻辑
    local result = q.console and q.console.result
    if result and not result._arkvim_handle_wrapped then
      result._arkvim_handle_wrapped = true
      result.handle = function(self, item)
        if item.last_testcase then
          self.last_testcase = item.last_testcase
        end
        if item._ and item._.submission then
          local status = item.status_code == 10 and "ac" or "notac"
          pcall(function()
            require("leetcode.cache.problemlist").change_status(q.q.title_slug, status)
          end)
          if status == "ac" then
            pcall(function()
              require("leetcode.config").stats.update_streak()
            end)
          end
        end
        vim.schedule(function()
          notify_result(q, item)
        end)
      end
    end

    -- :Leet run/test/submit 统一走我们的面板
    local console = q.console
    if console and not console._arkvim_run_wrapped then
      console._arkvim_run_wrapped = true
      console.run = function(_, submit)
        M.run_question(q, submit)
      end
      console.toggle = function()
        toggle_panel(q)
      end
      console.show = function()
        open_panel(q)
      end
      console.hide = function()
        close_panel(q)
      end
    end

    -- 题目窗口关闭时回收面板
    if q.winid and vim.api.nvim_win_is_valid(q.winid) then
      vim.api.nvim_create_autocmd("WinClosed", {
        pattern = tostring(q.winid),
        once = true,
        callback = function()
          close_panel(q)
          local pg = state.pages[q]
          if pg and pg.items then
            for _, it in ipairs(pg.items) do
              if it.kind ~= "question" and it.buf and vim.api.nvim_buf_is_valid(it.buf) then
                pcall(vim.api.nvim_buf_delete, it.buf, { force = true })
              end
            end
          end
          state.pages[q] = nil
          state.last_results[q] = nil
          if q.description and q.description.bufnr then
            local entry = state.images[q.description.bufnr]
            if entry then
              clear_placed_images(entry)
            end
          end
        end,
      })
    end
  end

  M.attach_code_buffer(q.bufnr, q)
  if q.description and q.description.bufnr then
    buffer_keymaps(q.description.bufnr, q)
  end
  ensure_page_state(q)
  vim.schedule(function()
    M.update_winbar(q)
    update_page_winbar(q)
    M.render_description_images(q)
  end)
end

function M.calendar_theme()
  local ok, theme = pcall(require, "arkvim.theme")
  local ok2, settings_mod = pcall(require, "arkvim.settings")
  local tcfg = {}
  if ok2 then
    tcfg = (settings_mod.get().theme or {})
  end
  local accent
  if ok then
    local palette = theme.read_palette(tcfg.palette)
    if palette and #palette > 0 then
      for _, c in ipairs(palette) do
        if type(c) == "string" and #c == 7 and c:match("^#%x%x%x%x%x%x$") then
          accent = c
        end
      end
      if palette[math.min(2, #palette)] and #palette >= 2 then
        accent = palette[2]
      elseif palette[1] then
        accent = palette[1]
      end
    end
  end
  accent = accent or "#7aa2f7"
  local bg = (tcfg.colors and tcfg.colors.cursorline) or "#1f2335"
  local function hex2rgb(h)
    return tonumber(h:sub(2, 3), 16) or 0, tonumber(h:sub(4, 5), 16) or 0, tonumber(h:sub(6, 7), 16) or 0
  end
  local function blend(a, b, t)
    local ar, ag, ab = hex2rgb(a)
    local br, bg2, bb = hex2rgb(b)
    local function mix(x, y)
      return math.floor(x + (y - x) * t + 0.5)
    end
    return string.format("#%02x%02x%02x", mix(ar, br), mix(ag, bg2), mix(ab, bb))
  end
  local colors = {}
  colors.calendar_0 = { fg = blend(bg, accent, 0.18) }
  for i = 10, 100, 10 do
    local ratio = 0.28 + (i / 100) * 0.72
    colors["calendar_" .. i] = { fg = blend(bg, accent, ratio) }
  end
  return colors
end

local stats_patched = false
local function patch_stats_classes()
  if stats_patched then
    return
  end
  local ok_solved, solved = pcall(require, "leetcode-ui.lines.solved")
  if ok_solved and solved then
    solved.progress_bar = function(self, width, solved_count, total_count, difficulty)
      local Line = require("leetcode-ui.line")
      local utils = require("leetcode-ui.utils")
      local line = Line()
      local solved_len = math.ceil(width * (solved_count / math.max(total_count, 1)))
      solved_len = math.max(0, math.min(width, solved_len))
      for _ = 1, solved_len do
        line:append("󰝤", utils.diff_to_hl(difficulty))
      end
      for _ = 1, width - solved_len do
        line:append("󰝤", utils.diff_to_hl(difficulty) .. "_alt")
      end
      return line
    end
  end
  local ok_cal, calendar = pcall(require, "leetcode-ui.lines.calendar")
  if ok_cal and calendar then
    local function square_hl(count, max_count)
      local perc = (count / math.max(max_count, 1)) * 100
      local num = math.min(100, math.ceil(perc / 10) * 10)
      return ("leetcode_calendar_%d"):format(num)
    end
    calendar.handle_weekdays = function(self)
      if self.curr_time > self.threshold then
        return
      end
      local curr = os.date("*t", self.curr_time)
      local count = self:get_submission(curr) or 0
      local NuiText = require("nui.text")
      local text = NuiText("◼", square_hl(count, self.max_sub_count))
      self.calendar_lines[curr.wday]:append(text)
      self.curr_time = self.curr_time + (60 * 60 * 24)
    end
    -- 标准 GitHub/LeetCode 风格：7 行 × 53 列均匀方格，不再按月份分块产生长短不一的空隙
    calendar.handle_res = function(self, res)
      self:clear()
      self.calendar = res.calendar
      local data = res.calendar.submission_calendar or {}
      local counts, max_count, last_year_sub = {}, 0, 0
      for ts, count in pairs(data) do
        local d = os.date("*t", tonumber(ts))
        local key = string.format("%04d-%02d-%02d", d.year, d.month, d.day)
        counts[key] = count
        max_count = math.max(max_count, count)
        last_year_sub = last_year_sub + count
      end
      self.max_sub_count = max_count
      self.last_year_sub_count = last_year_sub

      local Line = require("leetcode-ui.line")
      local NuiText = require("nui.text")
      local weeks = 53
      local now = os.date("*t")
      local today_ts = os.time({ year = now.year, month = now.month, day = now.day, hour = 12 })
      -- 当前周的周日作为最后一列
      local start_ts = today_ts - (now.wday - 1) * 86400 - (weeks - 1) * 7 * 86400
      local cell = "◼ "
      local prefix_w = 2
      local grid_width = prefix_w + weeks * 2

      -- 年份范围行
      local sd = os.date("*t", start_ts)
      local ed = os.date("*t", today_ts)
      local range_line = Line()
      range_line:append(string.format("  %d-%02d  ~  %d-%02d", sd.year, sd.month, ed.year, ed.month), "leetcode_alt")

      -- 月份标签行：在包含每月 1 号的那一列标记月份
      local labels = {}
      local seen_month = {}
      for w = 0, weeks - 1 do
        for off = 0, 6 do
          local ts = start_ts + (w * 7 + off) * 86400
          local d = os.date("*t", ts)
          if d.day == 1 then
            if ts <= today_ts then
              local mk = string.format("%d-%02d", d.year, d.month)
              if not seen_month[mk] then
                seen_month[mk] = true
                labels[#labels + 1] = { w = w, text = tostring(d.month) .. "月" }
              end
            end
            break
          end
        end
      end
      local month_line = string.rep(" ", prefix_w)
      local cur_col = prefix_w
      for _, lab in ipairs(labels) do
        local target = prefix_w + lab.w * 2
        if target > cur_col then
          local gap = target - cur_col
          month_line = month_line .. string.rep(" ", gap)
          cur_col = target
        end
        month_line = month_line .. lab.text
        cur_col = cur_col + vim.api.nvim_strwidth(lab.text)
      end
      local month_line_obj = Line()
      month_line_obj:append(month_line, "leetcode_alt")

      local row_labels = { "S ", "M ", "T ", "W ", "T ", "F ", "S " }
      self.calendar_lines = {}
      for r = 1, 7 do
        local line = Line()
        line:append(row_labels[r], "leetcode_alt")
        for w = 0, weeks - 1 do
          local ts = start_ts + (w * 7 + (r - 1)) * 86400
          local d = os.date("*t", ts)
          local key = string.format("%04d-%02d-%02d", d.year, d.month, d.day)
          local count = counts[key] or 0
          line:append(NuiText(cell, square_hl(count, max_count)))
        end
        self.calendar_lines[r] = line
      end
      self:handle_submissions()
      -- 显示顺序：年份范围、月份、7 行方格、底部统计
      self:append(range_line):endl()
      self:append(month_line_obj):endl()
      for _, line in ipairs(self.calendar_lines) do
        self:append(line):endl()
      end
      _Lc_state.menu:draw()
      _ = grid_width
    end
  end
  if ok_solved and ok_cal then
    stats_patched = true
  end
end

function M.patch_stats_menu()
  local ok_menu, Menu = pcall(require, "leetcode-ui.renderer.menu")
  if ok_menu and Menu and not Menu._arkvim_stats_wrapped then
    Menu._arkvim_stats_wrapped = true
    local orig = Menu.set_page
    Menu.set_page = function(self, name, ...)
      local res = orig(self, name, ...)
      if name == "stats" then
        patch_stats_classes()
      end
      return res
    end
  end
end

function M.setup()
  setup_highlights()
  if state.setup_done then
    return
  end
  state.setup_done = true

  local grp = vim.api.nvim_create_augroup("arkvim_leetcode_extra", { clear = true })
  vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter", "WinEnter", "WinNew", "FileType" }, {
    group = grp,
    callback = function(ev)
      local q = find_question_by_buf(ev.buf)
      if not q then
        return
      end
      if ev.buf == q.bufnr then
        M.attach_code_buffer(ev.buf, q)
      elseif q.description and ev.buf == q.description.bufnr then
        buffer_keymaps(ev.buf, q)
        update_page_winbar(q)
      else
        local pg = state.pages[q]
        if pg and pg.items then
          for _, it in ipairs(pg.items) do
            if it.buf == ev.buf then
              buffer_keymaps(ev.buf, q)
              update_page_winbar(q)
              break
            end
          end
        end
      end
    end,
  })
  vim.api.nvim_create_autocmd({ "VimResized", "WinNew", "WinClosed", "WinResized", "WinScrolled", "TabEnter", "TabLeave", "WinEnter", "BufWinEnter", "BufWinLeave" }, {
    group = grp,
    callback = function(ev)
      if ev.event == "VimResized" then
        cell_cache = nil
      end
      schedule_all_images()
    end,
  })

  vim.api.nvim_create_user_command("LeetTimer", function()
    M.timer_menu()
  end, { desc = "LeetCode 计时器" })
  vim.api.nvim_create_user_command("LeetPanel", function()
    local q = current_question()
    if q then
      toggle_panel(q)
    end
  end, { desc = "打开/关闭 LeetCode 测试面板" })
  vim.api.nvim_create_user_command("LeetRefresh", function()
    local q = current_question()
    if q then
      M.refresh(q)
    end
  end, { desc = "刷新当前 LeetCode 题目" })
  vim.api.nvim_create_user_command("LeetResult", function()
    local q = current_question()
    M.show_last_result(q)
  end, { desc = "显示上次 LeetCode 结果" })
  vim.api.nvim_create_user_command("LeetLang", function()
    local q = current_question()
    if q then
      M.choose_language(q)
    end
  end, { desc = "切换 LeetCode 语言" })
end

function M.toggle_panel(q)
  q = q or current_question()
  if q then
    toggle_panel(q)
  end
end

function M.on_leave()
  close_popup()
  stop_timer()
end

return M
