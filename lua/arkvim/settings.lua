-- arkvim/settings.lua — 加载根目录 config.lua 并与默认值合并

local M = {}

local defaults = {
  theme = {
    palette = "tokyonight",
    colorscheme = "tokyonight-night",
    transparent = "auto",
    background = "#000000",
    follow_system = true,
    cursor_color = "auto",
    cursor_text_color = "auto",
    colors = {
      comment = "#aeb6c2",
      constant = "#c2a878",
      cursorline = "#1f2335",
      ghost = "#8a94a8",
      linenr = "#b8c0cc",
      unused = "#96a1b8",
    },
  },
  editor = {
    leader = " ",
    expandtab = true,
    tabstop = 2,
    shiftwidth = 2,
    number = true,
    relativenumber = true,
    wrap = false,
    scrolloff = 4,
    timeoutlen = 300,
    ttimeoutlen = 10,
    blink_cursor = true,
    blink_on = 500,
    blink_off = 500,
  },
  format = {
    mode = "quit",
    timeout_ms = 10000,
  },
}

local cached ---@type table?

local function load_user()
  local path = vim.fn.stdpath("config") .. "/config.lua"
  if vim.fn.filereadable(path) == 0 then
    -- 兼容旧文件名 settings.lua
    path = vim.fn.stdpath("config") .. "/settings.lua"
  end
  local chunk, err = loadfile(path)
  if not chunk then
    vim.notify("config.lua 语法错误，已回退默认配置: " .. tostring(err), vim.log.levels.ERROR, { title = "ARKVIM" })
    return {}
  end
  local ok, data = pcall(chunk)
  if not ok then
    vim.notify("config.lua 加载失败: " .. tostring(data), vim.log.levels.ERROR, { title = "ARKVIM" })
    return {}
  end
  if type(data) ~= "table" then
    vim.notify("config.lua 必须 return 一个 Lua table", vim.log.levels.ERROR, { title = "ARKVIM" })
    return {}
  end
  return data
end

function M.get()
  if cached then
    return cached
  end
  local user = load_user()
  cached = vim.tbl_deep_extend("force", vim.deepcopy(defaults), user)
  return cached
end

function M.reload()
  cached = nil
  return M.get()
end

return M
