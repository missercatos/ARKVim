-- 自动从本机浏览器同步 LeetCode 登录 Cookie。
-- 浏览器优先级：Firefox（含 Firefox 系） > Chromium（Chrome/Chromium/Brave/Edge...）
-- 提取逻辑在 lua/arkvim/leetcode_cookie.py；这里负责验证、写入插件缓存并给出结果。
local M = {}

local uv = vim.uv or vim.loop

local function helper_path()
  return vim.fn.stdpath("config") .. "/lua/arkvim/leetcode_cookie.py"
end

local function leetcode_config()
  local ok, cfg = pcall(require, "leetcode.config")
  if ok then
    return cfg
  end
end

local function target_domain()
  local cfg = leetcode_config()
  local enabled = true
  if cfg and cfg.user and cfg.user.cn and cfg.user.cn.enabled ~= nil then
    enabled = cfg.user.cn.enabled
  end
  return enabled and "leetcode.cn" or "leetcode.com", enabled
end

local function cookie_path(is_cn)
  local cfg = leetcode_config()
  local cache = vim.fn.stdpath("cache") .. "/leetcode"
  if cfg and cfg.user and cfg.user.storage and cfg.user.storage.cache then
    cache = vim.fn.expand(cfg.user.storage.cache)
  end
  return cache .. "/cookie" .. (is_cn and "_cn" or "")
end

local function read_file(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local data = f:read("*a")
  f:close()
  return data and data:gsub("^%s+", ""):gsub("%s+$", "") or nil
end

local function write_file(path, content)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  local f, err = io.open(path, "w")
  if not f then
    return false, err
  end
  f:write(content)
  f:close()
  pcall(uv.fs_chmod, path, 384) -- 0600
  return true
end

local function delete_file(path)
  if uv.fs_stat(path) then
    pcall(os.remove, path)
  end
end

---@return table|nil, string|nil
local function extract_candidates(domain)
  if vim.fn.executable("python3") == 0 then
    return nil, "未找到 python3，无法读取浏览器 Cookie"
  end
  local helper = helper_path()
  if vim.fn.filereadable(helper) == 0 then
    return nil, "缺少脚本: " .. helper
  end

  local out = vim.fn.system({ "python3", helper, "--domain", domain })
  if vim.v.shell_error ~= 0 then
    return nil, "读取浏览器 Cookie 失败: " .. vim.trim(out or "")
  end
  local ok, data = pcall(vim.json.decode, out)
  if not ok or type(data) ~= "table" then
    return nil, "解析浏览器 Cookie 结果失败"
  end
  return data
end

local function auth_query(domain)
  if domain == "leetcode.cn" then
    return [[
      query globalData {
        userStatus {
          slug: userSlug
          name: username
          is_signed_in: isSignedIn
          is_premium: isPremium
          is_verified: isVerified
        }
      }
    ]]
  end
  return [[
    query globalData {
      userStatus {
        id: userId
        name: username
        is_signed_in: isSignedIn
        is_premium: isPremium
        is_verified: isVerified
      }
    }
  ]]
end

---@return string status, table|string detail
local function validate_cookie(cookie, domain)
  local csrf = cookie:match("csrftoken=([^;]+)")
  if not csrf then
    return "not_logged_in", "missing csrftoken"
  end
  if not cookie:match("LEETCODE_SESSION=([^;]+)") then
    return "not_logged_in", "missing LEETCODE_SESSION"
  end
  if vim.fn.executable("curl") == 0 then
    return "network_error", "未找到 curl"
  end

  local origin = "https://" .. domain .. "/"
  local payload = vim.json.encode({ query = auth_query(domain) })
  local args = {
    "curl",
    "-sS",
    "--max-time",
    "12",
    "https://" .. domain .. "/graphql/",
    "-H",
    "Content-Type: application/json",
    "-H",
    "x-csrftoken: " .. csrf,
    "-H",
    "Referer: " .. origin,
    "-H",
    "Origin: https://" .. domain,
    "-H",
    "User-Agent: Mozilla/5.0 (X11; Linux x86_64; rv:123.0) Gecko/20100101 Firefox/123.0",
    "-H",
    "Cookie: " .. cookie,
    "--data-binary",
    payload,
  }
  local out = vim.fn.system(args)
  if vim.v.shell_error ~= 0 then
    return "network_error", "curl 请求失败: " .. vim.trim(out or "")
  end
  local ok, res = pcall(vim.json.decode, out)
  if not ok or type(res) ~= "table" then
    return "network_error", "服务器返回无法解析: " .. vim.trim((out or ""):sub(1, 200))
  end
  local status = res.data and res.data.userStatus
  if status and status.is_signed_in == true then
    return "ok", status
  end
  return "not_logged_in", status
end

---同步一次 Cookie。可由 :Leet 入口自动调用，也可以手动 require("arkvim.leetcode_cookie").sync()
---@return table
function M.sync()
  local domain, is_cn = target_domain()
  local path = cookie_path(is_cn)
  local data, err = extract_candidates(domain)
  if not data then
    return { status = "error", message = err or "读取 Cookie 失败", path = path }
  end

  local candidates = data.candidates or {}
  local sources = data.sources or {}

  if #candidates == 0 then
    if #sources == 0 then
      local msg = ("未找到 Firefox/Chromium 的 Cookie 数据库；请先在浏览器登录 %s 后重试 :Leet"):format(domain)
      if data.errors and #data.errors > 0 then
        msg = msg .. "（" .. tostring(data.errors[1]) .. "）"
      end
      return { status = "no_browser", message = msg, path = path }
    end
    -- 浏览器存在，但当前没有该站点的登录态：删除旧 Cookie，让插件显示登录页
    delete_file(path)
    local msg = ("未在 Firefox/Chromium 中检测到 %s 的登录状态，请先在浏览器登录后重试 :Leet"):format(domain)
    return { status = "not_logged_in", message = msg, path = path }
  end

  local old = read_file(path)
  local last_reason = nil
  for _, item in ipairs(candidates) do
    local cookie = item.cookie
    local status, detail = validate_cookie(cookie, domain)
    if status == "ok" then
      local changed = old ~= cookie
      local ok, werr = write_file(path, cookie)
      if not ok then
        return { status = "error", message = "写入 Cookie 文件失败: " .. tostring(werr), path = path }
      end
      local username = detail.slug or detail.name or detail.id or ""
      return {
        status = "ok",
        browser = item.browser,
        profile = item.profile,
        username = username,
        changed = changed,
        path = path,
      }
    elseif status == "network_error" then
      -- 网络异常时先把浏览器里的最新 Cookie 写进去，让插件自己尝试认证
      local changed = old ~= cookie
      local ok = write_file(path, cookie)
      if ok then
        return {
          status = "network_error",
          message = "已更新浏览器 Cookie，但无法联网验证: " .. tostring(detail),
          browser = item.browser,
          changed = changed,
          path = path,
        }
      end
      last_reason = detail
    else
      last_reason = detail
    end
  end

  delete_file(path)
  local msg = ("浏览器中的 %s 登录状态无效或已过期，请重新登录后重试 :Leet"):format(domain)
  if type(last_reason) == "string" then
    msg = msg .. "（" .. last_reason .. "）"
  end
  return { status = "not_logged_in", message = msg, path = path }
end

---删除插件缓存中的 Cookie（仅用于调试/手动操作）
function M.clear()
  local _, is_cn = target_domain()
  delete_file(cookie_path(is_cn))
end

return M
