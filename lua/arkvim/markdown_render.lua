-- arkvim/markdown_render.lua — Markdown 渲染控制
-- * <leader>fm 手动开关当前 buffer 的 render-markdown 渲染
-- * 插入模式自动关闭渲染，退出插入模式自动恢复（仅恢复自动关闭的情况）
-- * 提供给 LeetCode 题解等无文件 markdown buffer 强制开启渲染的接口
local M = {}

local auto_disabled = {}

local function notify(msg, lvl)
  vim.notify(msg, lvl or vim.log.levels.INFO, { title = "markdown" })
end

local function ensure_loaded()
  if package.loaded["render-markdown"] then
    return true
  end
  local ok, lazy = pcall(require, "lazy")
  if ok then
    pcall(lazy.load, { plugins = { "render-markdown.nvim" } })
  end
  return package.loaded["render-markdown"] ~= nil
end

local function is_markdown(buf)
  local ft = vim.bo[buf].filetype
  if ft == "markdown" then
    return true
  end
  for _, part in ipairs(vim.split(ft, ".", { plain = true })) do
    if part == "markdown" then
      return true
    end
  end
  return false
end

---确保当前/指定 buffer 已加载并开启渲染
---@param buf? integer
function M.enable_buf(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  if not ensure_loaded() then
    return
  end
  local ok, manager = pcall(require, "render-markdown.core.manager")
  if not ok then
    return
  end
  if not manager.attached(buf) then
    pcall(manager.attach, buf)
  end
  if not manager.attached(buf) then
    return
  end
  pcall(manager.set_buf, buf, true)
  pcall(function()
    require("render-markdown").render({ buf = buf, force = true })
  end)
end

---@param buf? integer
function M.toggle(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  if not is_markdown(buf) then
    notify("当前 buffer 不是 Markdown", vim.log.levels.WARN)
    return
  end
  if not ensure_loaded() then
    notify("render-markdown.nvim 未加载", vim.log.levels.WARN)
    return
  end
  local ok, manager = pcall(require, "render-markdown.core.manager")
  if not ok then
    return
  end
  if not manager.attached(buf) then
    pcall(manager.attach, buf)
  end
  if not manager.attached(buf) then
    notify("当前 buffer 未附加到 render-markdown", vim.log.levels.WARN)
    return
  end
  local rm = require("render-markdown")
  local before = rm.get(buf)
  if before then
    manager.set_buf(buf, false)
    auto_disabled[buf] = nil
  else
    manager.set_buf(buf, true)
  end
  local after = rm.get(buf)
  notify("Markdown 渲染: " .. (after and "开启" or "关闭"))
end

function M.setup()
  if M._setup_done then
    return
  end
  M._setup_done = true

  vim.keymap.set("n", "<leader>fm", function()
    M.toggle()
  end, { silent = true, desc = "Markdown 渲染开关" })

  local grp = vim.api.nvim_create_augroup("arkvim_markdown_render", { clear = true })

  vim.api.nvim_create_autocmd("InsertEnter", {
    group = grp,
    callback = function()
      local buf = vim.api.nvim_get_current_buf()
      if not is_markdown(buf) or not package.loaded["render-markdown"] then
        return
      end
      local rm = require("render-markdown")
      if rm.get(buf) then
        auto_disabled[buf] = true
        pcall(function()
          require("render-markdown.core.manager").set_buf(buf, false)
        end)
      end
    end,
  })

  vim.api.nvim_create_autocmd("InsertLeave", {
    group = grp,
    callback = function()
      local buf = vim.api.nvim_get_current_buf()
      if not auto_disabled[buf] or not vim.api.nvim_buf_is_valid(buf) then
        return
      end
      auto_disabled[buf] = nil
      if vim.bo[buf].filetype == "markdown" and package.loaded["render-markdown"] then
        pcall(function()
          require("render-markdown.core.manager").set_buf(buf, true)
        end)
      end
    end,
  })

  vim.api.nvim_create_autocmd({ "BufWipeout", "BufDelete" }, {
    group = grp,
    callback = function(ev)
      auto_disabled[ev.buf] = nil
    end,
  })
end

return M
