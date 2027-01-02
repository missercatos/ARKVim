-- 格式化器过滤：本机未安装的 formatter 不提示报错。
-- 自动格式化已关闭，统一用 <leader>cf 手动格式化（LeetCode 代码 buffer 的 :w 单独处理）。
local M = {}

function M.setup()
  vim.g.autoformat = false
end

local function available(name)
  if type(name) ~= "string" then
    -- 复合 formatter（函数/表）无法静态判断，保留
    return true
  end
  local ok, fmt = pcall(function()
    return require("conform.formatters")[name]
  end)
  if not ok or type(fmt) ~= "table" then
    return false
  end
  local cmd = fmt.command
  if type(cmd) == "function" then
    return true
  end
  return type(cmd) == "string" and vim.fn.executable(cmd) == 1
end

function M.filter_missing()
  local ok, conform = pcall(require, "conform")
  if not ok then
    return
  end
  for ft, names in pairs(conform.formatters_by_ft or {}) do
    conform.formatters_by_ft[ft] = vim.tbl_filter(available, names)
  end
end

return M
