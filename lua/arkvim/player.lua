-- 打开音频/视频文件时，自动用外部 mpv 播放（不在 Neovim 内占内存）
local M = {}

local AUDIO_EXTS = {
  "mp3", "flac", "wav", "ogg", "oga", "opus", "m4a", "m4b", "aac",
  "wma", "ape", "aiff", "aif", "alac", "mid", "midi",
}
local VIDEO_EXTS = {
  "mp4", "m4v", "mov", "avi", "mkv", "webm", "flv", "wmv",
  "mpg", "mpeg", "3gp", "ogv", "ts", "m2ts",
}

local function ext_of(path)
  return type(path) == "string" and path:match("%.([^.]+)$")
end

function M.kind(path)
  local ext = ext_of(path)
  if not ext then return nil end
  ext = ext:lower()
  if vim.tbl_contains(AUDIO_EXTS, ext) then return "audio" end
  if vim.tbl_contains(VIDEO_EXTS, ext) then return "video" end
  return nil
end

function M.is_media(path)
  return M.kind(path) ~= nil
end

function M.play(path)
  local kind = M.kind(path)
  if not kind then return false end
  path = vim.fn.fnamemodify(path, ":p")
  if vim.fn.filereadable(path) ~= 1 then
    vim.notify("ARKVIM: 文件不存在: " .. path, vim.log.levels.WARN)
    return false
  end
  if vim.fn.executable("mpv") ~= 1 then
    vim.notify("ARKVIM: 未找到 mpv，无法播放媒体文件", vim.log.levels.WARN)
    return false
  end
  local cmd = { "mpv" }
  if kind == "audio" then
    vim.list_extend(cmd, { "--no-video", "--force-window=no" })
  end
  vim.list_extend(cmd, { "--", path })
  vim.fn.jobstart(cmd, { detach = true })
  return true
end

function M.play_buffer(buf)
  buf = (buf == nil or buf == 0) and vim.api.nvim_get_current_buf() or buf
  return M.play(vim.api.nvim_buf_get_name(buf))
end

local function fill_buffer(buf, file, kind)
  local label = kind == "video" and "视频" or "音频"
  local lines = {
    "▶ " .. vim.fn.fnamemodify(file, ":t"),
    "",
    label .. "文件已交给外部 mpv 播放。",
    file,
    "",
    "暂停 / 快进 / 后退等操作在 mpv 窗口或 mpv 终端中进行。",
    ":MediaPlay 可重新播放",
  }
  vim.bo[buf].modifiable = true
  vim.bo[buf].readonly = false
  vim.bo[buf].undolevels = -1
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].readonly = true
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].swapfile = false
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].modified = false
  vim.bo[buf].filetype = "media"
  vim.b[buf].arkvim_media = kind
end

function M.setup()
  local grp = vim.api.nvim_create_augroup("arkvim_player", { clear = true })
  local function on_read(args)
    local buf = args.buf
    local file = vim.api.nvim_buf_get_name(buf)
    local kind = M.kind(file)
    if not kind then return end
    fill_buffer(buf, file, kind)
    vim.schedule(function()
      if vim.api.nvim_buf_is_valid(buf) then
        M.play(file)
      end
    end)
  end

  for _, ext in ipairs(vim.list_extend(vim.deepcopy(AUDIO_EXTS), VIDEO_EXTS)) do
    vim.api.nvim_create_autocmd("BufReadCmd", {
      group = grp,
      pattern = { "*." .. ext:lower(), "*." .. ext:upper() },
      callback = on_read,
    })
  end

  vim.api.nvim_create_user_command("MediaPlay", function(args)
    local file = args.args ~= "" and args.args or vim.api.nvim_buf_get_name(0)
    if not M.is_media(file) then
      vim.notify("ARKVIM: 当前不是音频/视频文件", vim.log.levels.WARN)
      return
    end
    M.play(file)
  end, { nargs = "?", complete = "file", desc = "用外部 mpv 播放当前或指定音视频" })
end

return M
