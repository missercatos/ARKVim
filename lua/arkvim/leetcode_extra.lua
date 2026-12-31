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
    if pg and pg.sol_buf == buf then
      return q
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
  for _, id in ipairs(entry.ids or {}) do
    pcall(vim.ui.img.del, id)
  end
  entry.ids = {}
end

local function place_description_images(buf, win)
  local entry = state.images[buf]
  if not entry or #entry.items == 0 then
    return
  end
  clear_placed_images(entry)
  entry.ids = {}
  if not (win and vim.api.nvim_win_is_valid(win)) then
    return
  end
  if vim.api.nvim_win_get_buf(win) ~= buf then
    return
  end
  if vim.api.nvim_win_get_tabpage(win) ~= vim.api.nvim_get_current_tabpage() then
    return
  end
  local info = vim.fn.getwininfo(win)[1]
  if not info then
    return
  end
  local pos = vim.fn.win_screenpos(win)
  if not pos or pos[1] <= 0 or pos[2] <= 0 then
    return
  end
  local textoff = info.textoff or 0
  local width = vim.api.nvim_win_get_width(win) - textoff
  local height = vim.api.nvim_win_get_height(win)
  if width < 5 or height < 2 then
    return
  end
  local base_row, base_col = pos[1], pos[2] + textoff
  local bottom = base_row + height - 1
  for _, item in ipairs(entry.items) do
    if item.data and item.cols > 0 and item.rows > 0 then
      local sp = vim.fn.screenpos(win, item.line_start, 1)
      if sp and sp.row and sp.row > 0 and sp.row >= base_row and sp.row <= bottom then
        if sp.row + item.rows - 1 <= bottom then
          local col = base_col + math.max(0, math.floor((width - item.cols) / 2))
          local ok, id = pcall(vim.ui.img.set, item.data, {
            row = sp.row,
            col = col,
            width = item.cols,
            height = item.rows,
            zindex = 12,
          })
          if ok and type(id) == "number" then
            entry.ids[#entry.ids + 1] = id
          end
        end
      end
    end
  end
end

local function ensure_image_autocmds(buf, q)
  local entry = state.images[buf]
  if entry.augroup then
    return
  end
  local grp = vim.api.nvim_create_augroup("arkvim_leetcode_img_" .. buf, { clear = true })
  entry.augroup = grp
  local function schedule_place()
    vim.schedule(function()
      if not vim.api.nvim_buf_is_valid(buf) then
        return
      end
      local win = q.description and q.description.winid
      if win and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
        place_description_images(buf, win)
      end
    end)
  end
  vim.api.nvim_create_autocmd(
    { "WinScrolled", "WinResized", "VimResized", "BufWinEnter", "WinEnter" },
    { group = grp, buffer = buf, callback = schedule_place }
  )
  vim.api.nvim_create_autocmd("VimResized", {
    group = grp,
    callback = function()
      cell_cache = nil
      schedule_place()
    end,
  })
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
    entry = { gen = 0, items = {}, ids = {}, augroup = nil }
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
  local info = vim.fn.getwininfo(win)[1]
  if not info then
    return
  end
  local textoff = info.textoff or 0
  local avail_cols = math.max(20, vim.api.nvim_win_get_width(win) - textoff - 2)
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
        vim.api.nvim_buf_set_lines(buf, f.line - 1, f.line, false, { "🖼 图片", unpack(blanks) })
        items[#items + 1] = {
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
  place_description_images(buf, win)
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
  add((success and "✔ " or "✘ ") .. str(title), success and "LeetResultOk" or "LeetResultErr")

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

  local success = lines[1] and lines[1]:find("✔") ~= nil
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
    winbar = "%#LeetCodePanelTitle# ⚡ 输出结果 %=%#LeetCodePanelKey# <C-r> 刷新测试  <Tab> 测试用例  q 关闭 %*",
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

function M.run_question(q, submit)
  if not q then
    return
  end
  local p = open_panel(q)
  if not p then
    return
  end
  p.last_submit = submit and true or false
  panel_result_set(q, {
    submit and "⏳ 正在提交..." or "⏳ 正在运行测试...",
  }, { "LeetResultInfo" })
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
end


---------------------------------------------------------------------------
-- 题目/题解页面
---------------------------------------------------------------------------

local function ensure_page_state(q)
  local pg = state.pages[q]
  if not pg then
    pg = { page = "question" }
    state.pages[q] = pg
  end
  return pg
end

local function has_solution(q)
  local pg = state.pages[q]
  return pg ~= nil and pg.sol_buf ~= nil and vim.api.nvim_buf_is_valid(pg.sol_buf)
end

update_page_winbar = function(q)
  local win = q and q.description and q.description.winid
  if not (win and vim.api.nvim_win_is_valid(win)) then
    return
  end
  local pg = state.pages[q]
  local active = pg and pg.page or "question"
  local function tab(label, name)
    if active == name then
      return "%#LeetCodeTabActive# " .. label .. " × %*"
    end
    return "%#LeetCodeTabInactive# " .. label .. " × %*"
  end
  local bar
  if has_solution(q) then
    bar = " "
      .. tab("题目", "question")
      .. " "
      .. tab("题解", "solution")
      .. " %=%#LeetCodePanelKey# <S-h>/<S-l> 切换  <leader>bd 关闭 %*"
  else
    bar = " " .. tab("题目", "question") .. " %=%#LeetCodePanelKey# <S-l>/<leader>fq 题解 %*"
  end
  pcall(vim.api.nvim_set_option_value, "winbar", bar, { win = win })
end

local function show_page(q, page)
  local desc = q and q.description
  local win = desc and desc.winid
  if not (win and vim.api.nvim_win_is_valid(win)) then
    return
  end
  local pg = ensure_page_state(q)
  if page == "solution" and not has_solution(q) then
    page = "question"
  end
  local target = page == "solution" and pg.sol_buf or desc.bufnr
  if not (target and vim.api.nvim_buf_is_valid(target)) then
    page = "question"
    target = desc.bufnr
  end
  if page == "solution" then
    local entry = state.images[desc.bufnr]
    if entry then
      clear_placed_images(entry)
    end
  end
  pcall(vim.api.nvim_set_option_value, "winfixbuf", false, { win = win })
  pcall(vim.api.nvim_win_set_buf, win, target)
  pcall(vim.api.nvim_set_option_value, "winfixbuf", true, { win = win })
  pg.page = page
  update_page_winbar(q)
  if page == "question" then
    vim.schedule(function()
      if win and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == desc.bufnr then
        place_description_images(desc.bufnr, win)
      end
    end)
  end
end

local function delete_solution_page(q)
  local pg = state.pages[q]
  if not (pg and pg.sol_buf) then
    return
  end
  local sol = pg.sol_buf
  pg.sol_buf = nil
  pg.sol_slug = nil
  pg.sol_title = nil
  pg.page = "question"
  show_page(q, "question")
  if vim.api.nvim_buf_is_valid(sol) then
    pcall(vim.api.nvim_buf_delete, sol, { force = true })
  end
  update_page_winbar(q)
  vim.notify("题解页面已删除", vim.log.levels.INFO, { title = "leetcode.nvim" })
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
  local pg = state.pages[q]
  local cur = vim.api.nvim_get_current_buf()
  if pg and pg.sol_buf and vim.api.nvim_buf_is_valid(pg.sol_buf) and cur == pg.sol_buf then
    delete_solution_page(q)
  elseif pg and pg.page == "solution" and has_solution(q) then
    delete_solution_page(q)
  else
    exit_question_page(q)
  end
end

local function open_solution_article(q, node)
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
  local pg = ensure_page_state(q)
  local buf = pg.sol_buf
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    buf = vim.api.nvim_create_buf(false, true)
    buf_set_opts(buf, {
      buftype = "nofile",
      bufhidden = "hide",
      swapfile = false,
      buflisted = false,
      modifiable = true,
    })
  else
    pcall(vim.api.nvim_set_option_value, "modifiable", true, { buf = buf })
  end
  local lines = {}
  lines[#lines + 1] = "# " .. str(art.title or node.title or "题解")
  lines[#lines + 1] = ""
  lines[#lines + 1] = "> 来源: leetcode.cn · 作者: " .. str(node.author ~= "" and node.author or "anonymous")
  lines[#lines + 1] = "> <S-h> 返回题目 · <leader>fq 选择题解 · <leader>bd 关闭题解"
  lines[#lines + 1] = ""
  for _, l in ipairs(split_lines(art.content or "")) do
    lines[#lines + 1] = l
  end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  pcall(vim.api.nvim_set_option_value, "modifiable", false, { buf = buf })
  pcall(vim.api.nvim_set_option_value, "filetype", "markdown", { buf = buf })
  pcall(vim.api.nvim_set_option_value, "modified", false, { buf = buf })
  pg.sol_buf = buf
  pg.sol_slug = node.slug
  pg.sol_title = art.title or node.title
  buffer_keymaps(buf, q)
  show_page(q, "solution")
  vim.notify("已打开题解: " .. str(pg.sol_title), vim.log.levels.INFO, { title = "leetcode.nvim" })
end

local function open_solution_picker(q)
  local utils = require("leetcode.api.utils")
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
          open_solution_article(q, item.item)
        end)
      end,
    },
  })
end

function M.open_solution_article(q, node)
  return open_solution_article(q, node)
end

function M.open_solution(q)
  q = q or current_question()
  if not q then
    return
  end
  local pg = state.pages[q]
  if has_solution(q) then
    if pg and pg.page == "solution" then
      open_solution_picker(q)
    else
      show_page(q, "solution")
    end
  else
    open_solution_picker(q)
  end
end

function M.switch_page(q, page)
  q = q or current_question()
  if not q then
    return
  end
  if page == "solution" and not has_solution(q) then
    M.open_solution(q)
    return
  end
  show_page(q, page)
end

function M.is_leetcode_buffer(buf)
  if not buf or buf == 0 then
    buf = vim.api.nvim_get_current_buf()
  end
  local ft = vim.bo[buf].filetype
  if ft == "leetcode.nvim" or ft == "leetcode_testcase" or ft == "leetcode_result" then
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
    if pg and pg.sol_buf == buf then
      return true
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

buffer_keymaps = function(buf, q)
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return
  end
  local function map(lhs, rhs, desc)
    vim.keymap.set("n", lhs, rhs, { buffer = buf, silent = true, nowait = true, desc = desc })
  end
  map("<leader>ft", function()
    toggle_panel(q)
  end, "打开/关闭 LeetCode 测试面板")
  map("<leader>fl", function()
    M.choose_language(q)
  end, "切换 LeetCode 语言")
  map("<leader>fr", function()
    M.refresh(q)
  end, "刷新 LeetCode 题目")
  map("<leader>fT", function()
    M.timer_menu()
  end, "LeetCode 计时器")
  map("<leader>fk", function()
    M.show_last_result(q)
  end, "查看上次 LeetCode 结果")
  map("<leader>fq", function()
    M.open_solution(q)
  end, "查看题解")
  map("<leader>ff", function()
    local ok, cmd = pcall(require, "leetcode.command")
    if ok then
      cmd.problems()
    end
  end, "搜索 LeetCode 题目")
  map("<leader>bd", function()
    delete_current_page(q)
  end, "删除当前页面")
  map("<leader>-", function()
    vim.cmd("belowright split")
  end, "水平分屏")
  map("<leader>|", function()
    vim.cmd("belowright vsplit")
  end, "垂直分屏")
  map("<S-h>", function()
    M.switch_page(q, "question")
  end, "切换到题目页")
  map("<S-l>", function()
    M.switch_page(q, "solution")
  end, "切换到题解页")
  -- which-key 分组：LeetCode 缓冲区只显示自己的 space 菜单
  if not vim.b[buf].arkvim_leet_wk_groups then
    local ok, wk = pcall(require, "which-key")
    if ok then
      vim.b[buf].arkvim_leet_wk_groups = true
      pcall(function()
        wk.add({
          { "<leader>f", group = "leetcode", buffer = buf },
          { "<leader>b", group = "leetcode页面", buffer = buf },
        })
      end)
    end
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
        return orig_content(self, ...)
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
          if pg and pg.sol_buf and vim.api.nvim_buf_is_valid(pg.sol_buf) then
            pcall(vim.api.nvim_buf_delete, pg.sol_buf, { force = true })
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

function M.setup()
  setup_highlights()
  if state.setup_done then
    return
  end
  state.setup_done = true

  local grp = vim.api.nvim_create_augroup("arkvim_leetcode_extra", { clear = true })
  vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter", "FileType" }, {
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
        if pg and pg.sol_buf == ev.buf then
          buffer_keymaps(ev.buf, q)
          update_page_winbar(q)
        end
      end
    end,
  })
  vim.api.nvim_create_autocmd("VimResized", {
    group = grp,
    callback = function()
      cell_cache = nil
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
