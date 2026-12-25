-- arkvim/latex.lua — LaTeX 一键编译 + 保存自动编译 + 内嵌右侧 PDF 预览
--
-- * <leader>k（tex 文件里）：latexmk 编译，成功后打开/刷新右侧 PDF 预览
-- * <leader>K（tex 文件里）：只编译，不开预览
-- * <leader>v（tex 文件里）：SyncTeX 正向搜索，跳到 PDF 对应页并高亮
-- * BufWritePost *.tex：后台自动编译，若预览已打开则自动刷新当前页
-- * :ArkLatexPreview / :ArkLatexPreviewClose：手动打开/刷新或关闭预览
--
-- 预览由 arkvim.latex_preview 完成（vim.ui.img + pdftoppm），不再调用外部浏览器。
-- 编译器默认 xelatex（中文友好）；如果文件开头有
--   % !TEX program = lualatex / xelatex / pdflatex
-- 会优先使用魔法注释里的引擎。
-- 有 .latexmkrc 时 latexmk 会遵守它。

local M = {}

local uv = vim.uv or vim.loop

---@type table<string, integer> main path -> job id
local jobs = {}
---@type table<string, { main: string, opts: table }> main path -> queued compile request
local pending = {}
---@type table<string, uv_timer_t> main path -> debounce timer
local timers = {}
-- 最近一次编译请求的序号：避免多个主文件并行编译时，旧任务完成把预览切回去
local latest_seq = 0

--- 清理损坏的辅助文件（aux/out/toc），让下一次 latexmk 能从干净状态重跑
---@param main string
local function clean_aux(main)
  local base = main:gsub("%.tex$", "")
  for _, ext in ipairs({ ".aux", ".out", ".toc" }) do
    os.remove(base .. ext)
  end
end

local function latex_preview()
  return require("arkvim.latex_preview")
end

--- 是否是包含 \documentclass 的主文件
---@param path string
---@return boolean
local function is_main_tex(path)
  local f = io.open(path, "r")
  if not f then
    return false
  end
  local found = false
  for _ = 1, 100 do
    local line = f:read("*l")
    if not line then
      break
    end
    if line:find("\\documentclass", 1, true) then
      found = true
      break
    end
  end
  f:close()
  return found
end

--- 找当前 buffer 对应的主 .tex 文件
---@param buf? integer
---@return string?
function M.main(buf)
  buf = buf or 0

  -- vimtex 的 root 探测最准（会读 % !TEX root 等注释）
  local ok, main = pcall(vim.fn["vimtex#root#main"])
  if ok and type(main) == "string" and main ~= "" then
    return vim.fn.fnamemodify(main, ":p")
  end

  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then
    return nil
  end
  if is_main_tex(name) then
    return vim.fn.fnamemodify(name, ":p")
  end

  -- 当前是章节文件，且 vimtex 不可用：在同目录里找主文件
  local dir = vim.fs.dirname(name)
  for _, f in ipairs(vim.fn.glob(dir .. "/*.tex", false, true)) do
    if is_main_tex(f) then
      return vim.fn.fnamemodify(f, ":p")
    end
  end
  return nil
end

--- 读取 % !TEX program 魔法注释，返回 latexmk 引擎参数
---@param main string
---@return string
local function engine_flag(main)
  local f = io.open(main, "r")
  if f then
    for _ = 1, 10 do
      local line = f:read("*l")
      if not line then
        break
      end
      local prog = line:match("^%%%s*!%s*TEX%s+[Tt][Ss]%-[Pp]rogram%s*=%s*(%S+)")
        or line:match("^%%%s*!%s*TEX%s+[Pp]rogram%s*=%s*(%S+)")
      if prog then
        prog = prog:lower()
        f:close()
        if prog:find("lualatex", 1, true) then
          return "-lualatex"
        end
        if prog:find("xelatex", 1, true) then
          return "-xelatex"
        end
        if prog:find("pdflatex", 1, true) then
          return "-pdf"
        end
        return "-xelatex"
      end
    end
    f:close()
  end
  return "-xelatex" -- 默认：中文友好
end

--- 找编译出来的 PDF（支持 latexmkrc 把输出放到 build/ 的情况）
---@param main string
---@return string?
local function pdf_for(main)
  local expected = main:gsub("%.tex$", ".pdf")
  if vim.fn.filereadable(expected) == 1 then
    return expected
  end
  local root = vim.fs.dirname(main)
  local base = vim.fs.basename(expected)
  local matches = vim.fn.glob(root .. "/**/" .. base, false, true)
  if #matches > 0 then
    table.sort(matches, function(a, b)
      return vim.fn.getftime(a) > vim.fn.getftime(b)
    end)
    return matches[1]
  end
  -- 不要回退到目录里任意最新的 PDF：同目录可能有多个主文件（main.tex/new.tex）
  return nil
end

--- 编译主文件
---@param main string
---@param opts? { open?: boolean, quiet?: boolean, source_win?: integer }
function M.compile(main, opts)
  opts = opts or {}
  main = vim.fn.fnamemodify(main, ":p")
  local root = vim.fs.dirname(main)
  local key = main
  if not opts._seq then
    latest_seq = latest_seq + 1
    opts = vim.tbl_extend("keep", { _seq = latest_seq }, opts)
  end

  -- 取消同一个主文件等待中的保存编译（同目录其他 .tex 的编译互不影响）
  if timers[key] then
    timers[key]:stop()
  end
  -- 同一个主文件已有编译在跑时排队等待，不强杀 latexmk（中途杀掉会留下截断的 aux/out）
  if jobs[key] then
    pending[key] = { main = main, opts = opts }
    return
  end

  local cmd = {
    "latexmk",
    engine_flag(main),
    "-synctex=1",
    "-interaction=nonstopmode",
    "-file-line-error",
    "-halt-on-error",
    vim.fs.basename(main),
  }

  local out = {}
  local job ---@type integer
  job = vim.fn.jobstart(cmd, {
    cwd = root,
    -- 退出 Neovim 时不要强杀正在写 aux/out 的 latexmk，避免辅助文件被截断
    detach = true,
    stdout_buffered = true,
    stderr_buffered = true,
    on_stdout = function(_, data)
      if data then
        vim.list_extend(out, data)
      end
    end,
    on_stderr = function(_, data)
      if data then
        vim.list_extend(out, data)
      end
    end,
    on_exit = function(_, code)
      if jobs[key] ~= job then
        return
      end
      jobs[key] = nil

      local lines = {}
      for _, l in ipairs(out) do
        if l ~= "" then
          lines[#lines + 1] = l
        end
      end

      local function handle_result()
        if code == 0 then
          if not opts.quiet then
            vim.notify("LaTeX 编译完成", vim.log.levels.INFO, { title = "LaTeX" })
          end
          local pdf = pdf_for(main)
          if pdf then
            local preview = latex_preview()
            -- 手动编译强制打开预览；自动编译时若预览已打开：
            -- 同一主文件刷新内容并保持当前页，不同主文件切换为编译出的新 PDF。
            -- 只允许最新一次编译请求更新预览，避免旧任务晚完成把预览切回去。
            if opts._seq == latest_seq and (opts.open or preview.is_open()) then
              preview.show(main, pdf, {
                source_win = opts.source_win,
                keep_highlight = false,
              })
            end
          elseif opts.open then
            vim.notify("编译成功，但找不到 PDF 文件", vim.log.levels.WARN, { title = "LaTeX" })
          end
          return
        end

        -- 上次编译被外部中断时，aux/out 可能被截断；清理后自动重试一次
        local corrupt_aux = false
        for _, l in ipairs(lines) do
          if l:find("Runaway argument?", 1, true) or l:find("File ended while scanning use of \\@writefile", 1, true) then
            corrupt_aux = true
            break
          end
        end
        if corrupt_aux and not opts._clean_retry then
          clean_aux(main)
          if not pending[key] then
            pending[key] = {
              main = main,
              opts = vim.tbl_extend("force", {}, opts, { _clean_retry = true }),
            }
          end
          vim.notify("检测到损坏的辅助文件，已清理并重新编译…", vim.log.levels.INFO, { title = "LaTeX" })
          return
        end

        -- 失败：填 quickfix（file:line: message）并提示
        local items, errs = {}, {}
        for _, l in ipairs(lines) do
          local file, lnum, text = l:match("^(.-):(%d+):%s*(.*)$")
          if file and lnum then
            local abs = file:sub(1, 1) == "/" and file or (root .. "/" .. file)
            items[#items + 1] = { filename = abs, lnum = tonumber(lnum), text = text }
            errs[#errs + 1] = l
          end
        end
        if #items > 0 then
          vim.fn.setqflist(items, "r")
        end
        local msg = table.concat(vim.list_slice(errs, 1, 8), "\n")
        if msg == "" then
          msg = table.concat(vim.list_slice(lines, -8), "\n")
        end
        vim.notify(
          "LaTeX 编译失败 (exit " .. code .. ")\n" .. msg,
          vim.log.levels.ERROR,
          { title = "LaTeX", timeout = 8000 }
        )
      end

      local ok, err = pcall(handle_result)
      if not ok then
        vim.notify("LaTeX 编译结果处理失败: " .. tostring(err), vim.log.levels.ERROR, { title = "LaTeX" })
      end

      local queued = pending[key]
      pending[key] = nil
      if queued then
        vim.schedule(function()
          M.compile(queued.main, queued.opts)
        end)
      end
    end,
  })

  if job <= 0 then
    vim.notify("无法启动 latexmk", vim.log.levels.ERROR, { title = "LaTeX" })
    return
  end
  jobs[key] = job
  if not opts.quiet then
    vim.notify("LaTeX 编译中…", vim.log.levels.INFO, { title = "LaTeX" })
  end
end

--- 保存时编译（防抖 250ms；预览已打开时由编译成功回调自动刷新）
---@param buf integer
function M.compile_on_save(buf)
  local main = M.main(buf)
  if not main then
    return
  end
  local key = vim.fn.fnamemodify(main, ":p")
  local timer = timers[key]
  if not timer then
    timer = uv.new_timer()
    timers[key] = timer
  end
  timer:stop()
  timer:start(
    250,
    0,
    vim.schedule_wrap(function()
      if vim.api.nvim_buf_is_valid(buf) then
        M.compile(main, { quiet = true })
      end
    end)
  )
end

--- 当前 buffer：编译，可选打开右侧 PDF 预览
---@param open boolean
function M.compile_current(open)
  local main = M.main(0)
  if not main then
    vim.notify(
      "找不到 LaTeX 主文件（需要包含 \\documentclass 的 .tex）",
      vim.log.levels.WARN,
      { title = "LaTeX" }
    )
    return
  end
  M.compile(main, {
    open = open,
    source_win = open and vim.api.nvim_get_current_win() or nil,
  })
end

--- 打开/刷新当前 tex 对应的右侧预览（不编译）
function M.preview_current()
  local main = M.main(0)
  if not main then
    vim.notify(
      "找不到 LaTeX 主文件（需要包含 \\documentclass 的 .tex）",
      vim.log.levels.WARN,
      { title = "LaTeX" }
    )
    return
  end
  local pdf = pdf_for(main)
  if not pdf then
    vim.notify("还没有 PDF，先编译一次…", vim.log.levels.INFO, { title = "LaTeX" })
    M.compile(main, { open = true, source_win = vim.api.nvim_get_current_win() })
    return
  end
  latex_preview().show(main, pdf, {
    source_win = vim.api.nvim_get_current_win(),
    keep_highlight = false,
  })
end

--- SyncTeX 正向搜索：光标位置 -> PDF 页 + 高亮框
function M.sync_current()
  local main = M.main(0)
  if not main then
    vim.notify(
      "找不到 LaTeX 主文件（需要包含 \\documentclass 的 .tex）",
      vim.log.levels.WARN,
      { title = "LaTeX" }
    )
    return
  end
  local pdf = pdf_for(main)
  if not pdf then
    vim.notify("找不到 PDF，请先编译（<leader>k）", vim.log.levels.WARN, { title = "LaTeX" })
    return
  end
  if vim.fn.executable("synctex") ~= 1 then
    vim.notify("找不到 synctex 命令（TeX Live 应自带）", vim.log.levels.WARN, { title = "LaTeX" })
    return
  end

  local root = vim.fs.dirname(main)
  local abs = vim.api.nvim_buf_get_name(0)
  local rel = abs
  if vim.fs.relpath then
    rel = vim.fs.relpath(root, abs) or abs
  end
  rel = rel:gsub("\\", "/")

  local cur = vim.api.nvim_win_get_cursor(0)
  local line, col = cur[1], cur[2] + 1
  local cmd = {
    "synctex",
    "view",
    "-i",
    string.format("%d:%d:%s", line, col, rel),
    "-o",
    pdf,
  }
  local obj = vim.system(cmd, { cwd = root, text = true })
  local ok, res = pcall(function()
    return obj:wait(3000)
  end)
  if not ok or not res or res.code ~= 0 then
    vim.notify("SyncTeX 查询失败", vim.log.levels.WARN, { title = "LaTeX" })
    return
  end

  -- 只取第一条匹配记录（Page + h/v/W/H 包围盒）
  local rec = {}
  local seen_page = false
  for raw in (res.stdout or ""):gmatch("[^\n]+") do
    local l = vim.trim(raw)
    if not seen_page then
      local p = l:match("^Page:(%d+)$")
      if p then
        rec.page = tonumber(p)
        seen_page = true
      end
    else
      local k, v = l:match("^([xXyYhHvVWw]):([%-%d%.]+)$")
      if k then
        rec[k] = tonumber(v)
      end
      if l:match("^before:") then
        break
      end
    end
  end
  if not rec.page then
    vim.notify(
      "SyncTeX 未找到当前位置（先保存编译，并确认 PDF 带 -synctex=1）",
      vim.log.levels.WARN,
      { title = "LaTeX" }
    )
    return
  end

  local box = {
    page = rec.page,
    x = rec.h or rec.x or 0,
    y = rec.v or rec.y or 0,
    w = rec.W or 0,
    h = rec.H or 0,
  }
  latex_preview().show(main, pdf, {
    page = rec.page,
    box = box,
    reuse = true,
    source_win = vim.api.nvim_get_current_win(),
  })
end

function M.setup()
  local grp = vim.api.nvim_create_augroup("arkvim_latex", { clear = true })

  -- tex 文件里的 <leader>k / <leader>K / <leader>v 覆盖全局键
  vim.api.nvim_create_autocmd("FileType", {
    group = grp,
    pattern = { "tex", "plaintex" },
    callback = function(args)
      vim.keymap.set("n", "<leader>k", function()
        M.compile_current(true)
      end, { buffer = args.buf, silent = true, nowait = true, desc = "LaTeX 编译并右侧预览" })
      vim.keymap.set("n", "<leader>K", function()
        M.compile_current(false)
      end, { buffer = args.buf, silent = true, nowait = true, desc = "LaTeX 仅编译" })
      vim.keymap.set("n", "<leader>v", function()
        M.sync_current()
      end, { buffer = args.buf, silent = true, nowait = true, desc = "LaTeX SyncTeX 跳到预览位置" })
    end,
  })

  -- 保存自动编译
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = grp,
    pattern = { "*.tex" },
    callback = function(args)
      M.compile_on_save(args.buf)
    end,
  })

  vim.api.nvim_create_user_command("ArkLatexPreview", function()
    M.preview_current()
  end, { desc = "打开/刷新 LaTeX 内嵌 PDF 预览" })

  vim.api.nvim_create_user_command("ArkLatexPreviewClose", function()
    latex_preview().close()
  end, { desc = "关闭 LaTeX 内嵌 PDF 预览" })

  vim.api.nvim_create_user_command("ArkLatexPage", function(args)
    local page = tonumber(args.args)
    if not page then
      vim.notify("用法: :ArkLatexPage <页码>", vim.log.levels.WARN, { title = "LaTeX" })
      return
    end
    latex_preview().goto_page(page)
  end, { nargs = 1, desc = "跳转到 LaTeX 预览的指定页" })

  -- 退出时只清理等待中的定时器；正在运行的 detached latexmk 让它写完产物
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = grp,
    callback = function()
      for _, t in pairs(timers) do
        t:stop()
        t:close()
      end
      timers, jobs, pending = {}, {}, {}
    end,
  })
end

return M
