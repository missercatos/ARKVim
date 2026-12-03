-- arkvim/latex.lua — LaTeX 一键编译 + 保存自动编译 + 浏览器打开 PDF
--
-- * <leader>k（tex 文件里）：latexmk 编译，成功后用浏览器打开 PDF
-- * <leader>K（tex 文件里）：只编译，不打开
-- * BufWritePost *.tex：后台自动编译（不打开浏览器，避免每次保存弹标签页）
--
-- 编译器默认 xelatex（中文友好）；如果文件开头有
--   % !TEX program = lualatex / xelatex / pdflatex
-- 会优先使用魔法注释里的引擎。
-- 有 .latexmkrc 时 latexmk 会遵守它。

local M = {}

local uv = vim.uv or vim.loop

---@type table<string, integer> root -> job id
local jobs = {}
---@type table<string, uv_timer_t> root -> debounce timer
local timers = {}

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
  local pdfs = vim.fn.glob(root .. "/**/*.pdf", false, true)
  table.sort(pdfs, function(a, b)
    return vim.fn.getftime(a) > vim.fn.getftime(b)
  end)
  return pdfs[1]
end

--- 用浏览器打开 PDF
---@param pdf string
---@return boolean
function M.open_pdf(pdf)
  local uri = (vim.uri_from_fname and vim.uri_from_fname(pdf)) or ("file://" .. pdf)
  local candidates = {
    { "firefox", "--new-tab" },
    { "chromium" },
    { "google-chrome-stable" },
    { "brave-browser" },
    { "microsoft-edge-stable" },
    { "microsoft-edge" },
  }
  for _, b in ipairs(candidates) do
    if vim.fn.executable(b[1]) == 1 then
      local cmd = { b[1] }
      vim.list_extend(cmd, b[2] and { b[2], uri } or { uri })
      vim.fn.jobstart(cmd, { detach = true })
      return true
    end
  end
  if vim.fn.executable("xdg-open") == 1 then
    vim.fn.jobstart({ "xdg-open", uri }, { detach = true })
    return true
  end
  vim.notify("找不到可用浏览器（firefox/chromium/xdg-open）", vim.log.levels.ERROR, { title = "LaTeX" })
  return false
end

--- 编译主文件
---@param main string
---@param opts? { open?: boolean, quiet?: boolean }
function M.compile(main, opts)
  opts = opts or {}
  main = vim.fn.fnamemodify(main, ":p")
  local root = vim.fs.dirname(main)

  -- 取消同一目录里等待中的保存编译
  if timers[root] then
    timers[root]:stop()
  end
  -- 取消上一次编译，避免连续保存时多个 latexmk 抢同一个 aux
  if jobs[root] then
    pcall(vim.fn.jobstop, jobs[root])
    jobs[root] = nil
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
      if jobs[root] ~= job then
        return
      end
      jobs[root] = nil

      local lines = {}
      for _, l in ipairs(out) do
        if l ~= "" then
          lines[#lines + 1] = l
        end
      end

      if code == 0 then
        if not opts.quiet then
          vim.notify("LaTeX 编译完成", vim.log.levels.INFO, { title = "LaTeX" })
        end
        if opts.open then
          local pdf = pdf_for(main)
          if pdf then
            M.open_pdf(pdf)
          else
            vim.notify("编译成功，但找不到 PDF 文件", vim.log.levels.WARN, { title = "LaTeX" })
          end
        end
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
    end,
  })

  if job <= 0 then
    vim.notify("无法启动 latexmk", vim.log.levels.ERROR, { title = "LaTeX" })
    return
  end
  jobs[root] = job
  if not opts.quiet then
    vim.notify("LaTeX 编译中…", vim.log.levels.INFO, { title = "LaTeX" })
  end
end

--- 保存时编译（防抖 250ms，不打开浏览器）
---@param buf integer
function M.compile_on_save(buf)
  local main = M.main(buf)
  if not main then
    return
  end
  local root = vim.fs.dirname(main)
  local timer = timers[root]
  if not timer then
    timer = uv.new_timer()
    timers[root] = timer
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

--- 当前 buffer：编译，可选打开浏览器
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
  M.compile(main, { open = open })
end

function M.setup()
  local grp = vim.api.nvim_create_augroup("arkvim_latex", { clear = true })

  -- tex 文件里的 <leader>k / <leader>K 覆盖全局编译键
  vim.api.nvim_create_autocmd("FileType", {
    group = grp,
    pattern = { "tex", "plaintex" },
    callback = function(args)
      vim.keymap.set("n", "<leader>k", function()
        M.compile_current(true)
      end, { buffer = args.buf, silent = true, nowait = true, desc = "LaTeX 编译并打开 PDF" })
      vim.keymap.set("n", "<leader>K", function()
        M.compile_current(false)
      end, { buffer = args.buf, silent = true, nowait = true, desc = "LaTeX 仅编译" })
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

  -- 退出时清理
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = grp,
    callback = function()
      for _, t in pairs(timers) do
        t:stop()
        t:close()
      end
      for _, j in pairs(jobs) do
        pcall(vim.fn.jobstop, j)
      end
      timers, jobs = {}, {}
    end,
  })
end

return M
