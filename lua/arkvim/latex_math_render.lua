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
      if img.opts and img.opts.type == "math" then
        if inserting then
          img:hide()
        else
          -- 普通模式：包括光标所在行在内都渲染显示
          img:show()
        end
      else
        img:show()
        if hide[img.id] and img.opts and img.opts.conceal then
          img:hide()
        end
      end
    end
  end
end

function M.setup()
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
    end,
  })

  -- 初始化当前状态；如果初始文件就是 tex，稍后 Snacks 创建 inline 实例时会再次刷新
  apply()
end

return M
