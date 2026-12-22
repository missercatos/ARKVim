-- arkvim/format.lua — 格式化器过滤 + 保存/退出时的格式化策略
--
-- 策略：
--   * 普通 :w 保存不自动格式化，避免大文件（尤其 LaTeX 的 latexindent）
--     同步阻塞导致光标卡顿
--   * :wq / :x / :wqa / :xa / ZZ 等「保存并退出」时自动格式化
--   * 手动 <leader>cf 仍可随时格式化
--
-- 同时过滤本机没装的 formatter，避免保存时弹 “command not found” 通知。
local M = {}

local save_quit = false

local SAVE_QUIT_COMMANDS = {
  wq = true,
  wqa = true,
  wqall = true,
  x = true,
  xit = true,
  exit = true,
  xa = true,
  xall = true,
}

local function is_save_quit_command(cmd)
  if not cmd or cmd == "" then
    return false
  end
  -- 允许范围/计数等前缀，取实际命令名（忽略后面的参数和 !）
  local word = cmd:match("^%s*[%d%.,;'<>+%-%s]*([%a]+)")
  return word ~= nil and SAVE_QUIT_COMMANDS[word:lower()] == true
end

local function format_buffer(buf)
  local format_cfg = require("arkvim.settings").get().format or {}
  local timeout_ms = tonumber(format_cfg.timeout_ms) or 10000
  local ok, conform = pcall(require, "conform")
  if ok and type(conform.format) == "function" then
    local formatted = pcall(conform.format, {
      bufnr = buf,
      async = false,
      timeout_ms = timeout_ms,
      lsp_format = "fallback",
    })
    if formatted then
      return
    end
  end
  if type(LazyVim) == "table" and LazyVim.format then
    pcall(LazyVim.format, { force = true, buf = buf })
  end
end

--- 按 settings.format.mode 设置格式化时机：
---   quit   = 普通 :w 不格式化，仅 :wq/:x/:wqa/:xa/ZZ 与手动 <leader>cf
---   always = 每次保存都格式化
---   off    = 只在手动 <leader>cf 时格式化
function M.setup()
  local format_cfg = require("arkvim.settings").get().format or {}
  local mode = format_cfg.mode
  if mode ~= "quit" and mode ~= "always" and mode ~= "off" then
    mode = "quit"
  end

  vim.g.autoformat = mode == "always"
  if mode ~= "quit" then
    return
  end

  local grp = vim.api.nvim_create_augroup("arkvim_format_save_quit", { clear = true })

  vim.api.nvim_create_autocmd("CmdlineLeave", {
    group = grp,
    callback = function()
      if vim.fn.getcmdtype() ~= ":" then
        return
      end
      if is_save_quit_command(vim.fn.getcmdline()) then
        save_quit = true
        vim.schedule(function()
          save_quit = false
        end)
      end
    end,
  })

  vim.api.nvim_create_autocmd("BufWritePre", {
    group = grp,
    callback = function(args)
      if save_quit then
        format_buffer(args.buf)
      end
    end,
  })

  -- 内置 ZZ 不经过命令行模式，单独映射以触发保存前格式化
  vim.keymap.set("n", "ZZ", function()
    save_quit = true
    local ok, err = pcall(vim.cmd, "wq")
    save_quit = false
    if not ok then
      vim.api.nvim_echo({ { tostring(err), "ErrorMsg" } }, true, {})
    end
  end, { desc = "保存并退出（自动格式化）", silent = true })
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
