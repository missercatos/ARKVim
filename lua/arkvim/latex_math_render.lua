-- arkvim/latex_math_render.lua — LaTeX 数学公式按模式渲染
--
-- 需求：
--   * 插入模式（正在写公式）：不渲染公式，显示 LaTeX 源码，避免遮挡输入
--   * 普通模式（按 Esc 退出后）：渲染公式最终样式
--
-- 通过动态切换 Snacks.image 的 math.enabled 并刷新 inline image 实现；
-- 同时接管 Snacks.image.inline 的 conceal 行为，让普通模式下光标所在行的公式也照常显示。

local M = {}

---@type table<integer, table>
local instances = {}
local scheduled = false
local current_want ---@type boolean|nil

local function is_tex_buf(buf)
  if not (type(buf) == "number" and vim.api.nvim_buf_is_valid(buf)) then
    return false
  end
  local ft = vim.bo[buf].filetype
  return ft == "tex" or ft == "plaintex"
end

local function is_insert_mode()
  local mode = vim.api.nvim_get_mode().mode
  local first = mode:sub(1, 1):lower()
  return first == "i" or first == "r"
end

local function image_config()
  local ok, mod = pcall(require, "snacks.image")
  if ok and mod and mod.config then
    return mod.config
  end
  local ok2, snacks = pcall(require, "snacks")
  if ok2 and snacks and snacks.image and snacks.image.config then
    return snacks.image.config
  end
  return nil
end

--- 触发某个 LaTeX buffer 的 Snacks inline 更新
local function refresh_buffer(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local inst = instances[buf]
  if inst then
    local ok = pcall(function()
      inst:update()
      inst:conceal()
    end)
    if ok then
      return
    end
  end
  -- 兜底：setup 之前 Snacks 可能已经创建了 inline 实例（未经过我们包装的 new）
  pcall(vim.api.nvim_exec_autocmds, "WinScrolled", { buffer = buf, modeline = false })
end

local function apply()
  local cfg = image_config()
  if not cfg or not cfg.math then
    return
  end
  local buf = vim.api.nvim_get_current_buf()
  local want = is_tex_buf(buf) and not is_insert_mode()
  if current_want == want then
    return
  end
  current_want = want
  cfg.math.enabled = want

  for b in pairs(instances) do
    if vim.api.nvim_buf_is_valid(b) and (is_tex_buf(b) or not want) then
      refresh_buffer(b)
    end
  end

  if is_tex_buf(buf) and not instances[buf] then
    refresh_buffer(buf)
  end
end

local function schedule_apply()
  if scheduled then
    return
  end
  scheduled = true
  vim.schedule(function()
    scheduled = false
    apply()
  end)
end

-- 公式渲染会单独生成一个 standalone .tex 片段；有些宏包不能在 pdflatex 下使用
local INCOMPATIBLE_PACKAGES = {
  xeCJK = true,
  xeCJKfntef = true,
  ctex = true,
  fontspec = true,
  ["unicode-math"] = true,
  polyglossia = true,
  xltxtra = true,
  xunicode = true,
  luatexja = true,
  luacode = true,
  minted = true,
}

local PREAMBLE_DEF_COMMANDS = {
  newcommand = true,
  renewcommand = true,
  providecommand = true,
  DeclareRobustCommand = true,
  DeclareMathOperator = true,
  NewDocumentCommand = true,
  RenewDocumentCommand = true,
  ProvideDocumentCommand = true,
  DeclareDocumentCommand = true,
  NewExpandableDocumentCommand = true,
  DeclareExpandableDocumentCommand = true,
  DeclarePairedDelimiter = true,
  def = true,
  gdef = true,
  edef = true,
  xdef = true,
  let = true,
}

local preamble_cache = {}

local function line_brace_delta(line)
  local depth = 0
  local i = 1
  while i <= #line do
    local c = line:sub(i, i)
    if c == "\\" then
      i = i + 2
    elseif c == "%" then
      break
    else
      if c == "{" then
        depth = depth + 1
      elseif c == "}" then
        depth = depth - 1
      end
      i = i + 1
    end
  end
  return depth
end

local function extract_preamble_defs(buf)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local out = {}
  local i = 1
  while i <= #lines do
    local line = lines[i]
    if line:find("\\begin%s*{document}") then
      break
    end
    local trimmed = line:gsub("^%s+", "")
    local cmd = trimmed:match("^\\([%a]+)")
    if cmd and PREAMBLE_DEF_COMMANDS[cmd] then
      local block = { line }
      local depth = line_brace_delta(line)
      i = i + 1
      while i <= #lines and depth > 0 do
        line = lines[i]
        block[#block + 1] = line
        depth = depth + line_brace_delta(line)
        i = i + 1
      end
      out[#out + 1] = table.concat(block, "\n")
    else
      i = i + 1
    end
  end
  return table.concat(out, "\n")
end

local function get_preamble_defs(buf)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local cached = preamble_cache[buf]
  if cached and cached.tick == tick then
    return cached.text
  end
  local text = extract_preamble_defs(buf)
  preamble_cache[buf] = { tick = tick, text = text }
  return text
end

local function patch_math_snippet()
  local ok, doc = pcall(require, "snacks.image.doc")
  if not ok or not doc or doc._arkvim_math_patched then
    return
  end
  doc._arkvim_math_patched = true

  -- 公式片段不要引入 xeCJK/fontspec 等需要 XeTeX/LuaTeX 的宏包
  local orig_get_packages = doc.get_packages
  doc.get_packages = function(buf)
    local packages = orig_get_packages(buf) or {}
    local ret = {}
    for _, pkg in ipairs(packages) do
      if not INCOMPATIBLE_PACKAGES[pkg] then
        ret[#ret + 1] = pkg
      end
    end
    return ret
  end

  -- 自动把当前文档前言的 \newcommand / \def 等定义注入公式片段
  local orig_get_header = doc.get_header
  doc.get_header = function(buf)
    local base = orig_get_header(buf) or ""
    local defs = get_preamble_defs(buf)
    if base == "" then
      return defs
    end
    if defs == "" then
      return base
    end
    return base .. "\n" .. defs
  end

  -- 把 ${header} 移到 \begin{document} 之前，让宏定义位于导言区
  local cfg = image_config()
  local latex = cfg and cfg.math and cfg.math.latex
  if latex and type(latex.tpl) == "string" then
    local mark = "${header}"
    local begin_pos = latex.tpl:find("\\begin{document}", 1, true)
    local header_pos = latex.tpl:find(mark, 1, true)
    if begin_pos and header_pos and header_pos > begin_pos then
      local before = latex.tpl:sub(1, begin_pos - 1)
      local rest = latex.tpl:sub(begin_pos)
      local p = rest:find(mark, 1, true)
      if p then
        rest = rest:sub(1, p - 1) .. rest:sub(p + #mark)
      end
      latex.tpl = before .. mark .. "\n" .. rest
    end
  end
end

local function patch_inline()
  local ok, inline = pcall(require, "snacks.image.inline")
  if not ok or not inline or inline._arkvim_latex_patched then
    return
  end
  inline._arkvim_latex_patched = true

  local orig_new = inline.new
  inline.new = function(buf)
    local inst = orig_new(buf)
    instances[buf] = inst
    schedule_apply()
    return inst
  end

  local orig_conceal = inline.conceal
  inline.conceal = function(self)
    if not is_tex_buf(self.buf) then
      return orig_conceal(self)
    end

    local mode = (vim.api.nvim_get_mode().mode or ""):sub(1, 1):lower()
    local inserting = mode == "i" or mode == "r"
    local concealcursor = vim.wo.concealcursor

    -- 非公式图片仍按 Snacks 原有规则（光标行隐藏）
    local hide = {}
    if not concealcursor:find(mode) then
      local from, to = vim.fn.line("v"), vim.fn.line(".")
      hide = self:get(math.min(from, to), math.max(from, to))
    end

    for _, img in pairs(self.imgs) do
      if inserting then
        -- 插入模式：所有公式都不渲染
        if img.opts and img.opts.type == "math" then
          img:hide()
        else
          img:show()
          if hide[img.id] and img.opts and img.opts.conceal then
            img:hide()
          end
        end
      elseif hide[img.id] then
        -- 普通模式：光标所在行的公式不渲染，显示源码
        img:hide()
      else
        -- 其他行正常渲染
        img:show()
      end
    end
  end
end

function M.setup()
  patch_math_snippet()
  patch_inline()

  local grp = vim.api.nvim_create_augroup("arkvim_latex_math_render", { clear = true })
  vim.api.nvim_create_autocmd(
    { "ModeChanged", "InsertEnter", "InsertLeave", "BufEnter", "BufWinEnter", "FileType", "TabEnter", "WinEnter" },
    {
      group = grp,
      callback = schedule_apply,
    }
  )
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = grp,
    callback = function(args)
      instances[args.buf] = nil
      preamble_cache[args.buf] = nil
    end,
  })

  -- 初始化当前状态；如果初始文件就是 tex，稍后 Snacks 创建 inline 实例时会再次刷新
  apply()
end

return M
