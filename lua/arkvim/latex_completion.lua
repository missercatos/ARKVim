-- arkvim/latex_completion.lua — 补充当前文档加载的 LaTeX 宏包/文档类命令补全
--
-- texlab 自带的补全数据库是静态的，部分新建/第三方宏包及宏包里的命令可能缺失，
-- 默认 fuzzy 匹配还容易被大量无关内置命令挤掉。这里在 blink.cmp 的 LSP 补全结果上：
--   * 解析当前文档的 \usepackage / \RequirePackage / \documentclass / \LoadClass
--   * 优先读取 vimtex 已整理好的宏包命令表，缺失时扫描本机 .sty/.cls 源文件
--   * 解析文档里 \newcommand / \NewDocumentCommand 等自定义命令
--   * 只按当前输入的命令前缀补充，并按命令名去重，不重复菜单项
--
-- 由 blink.cmp 的 lsp.transform_items 调用。

local M = {}

local pkg_cache = {} ---@type table<string, { commands: table<string, string|boolean>, envs: table<string, boolean>, done: boolean }>
local complete_dir_cache ---@type string|false|nil

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function complete_dir()
  if complete_dir_cache ~= nil then
    return complete_dir_cache or nil
  end
  local file = vim.api.nvim_get_runtime_file("autoload/vimtex/complete/default", false)[1]
  if file then
    complete_dir_cache = vim.fs.dirname(file)
    return complete_dir_cache
  end
  -- vimtex 尚未加入 rtp 时按默认 lazy 路径找一下
  local fallback = vim.fn.stdpath("data") .. "/lazy/vimtex/autoload/vimtex/complete"
  if vim.fn.isdirectory(fallback) == 1 then
    complete_dir_cache = fallback
    return complete_dir_cache
  end
  complete_dir_cache = false
  return nil
end

local function read_file(path)
  local f = io.open(path, "rb")
  if not f then
    return nil
  end
  local stat = vim.uv.fs_stat(path)
  if stat and stat.size and stat.size > 4 * 1024 * 1024 then
    f:close()
    return nil
  end
  local data = f:read("*a")
  f:close()
  return data
end

local function valid_command_name(name)
  return name
    and #name > 0
    and #name <= 48
    and name:match("^[A-Za-z]+$") ~= nil
end

local function add_command(out, name, detail)
  if valid_command_name(name) and out.commands[name] == nil then
    out.commands[name] = detail or true
  end
end

local CMD_PATTERNS = {
  -- \newcommand{\foo} / \newcommand\foo / \newcommand*...
  "\\[nN]ewcommand%*?%s*%{?%s*\\([%a@]+)",
  "\\[rR]enewcommand%*?%s*%{?%s*\\([%a@]+)",
  "\\[pP]rovidecommand%*?%s*%{?%s*\\([%a@]+)",
  "\\DeclareRobustCommand%*?%s*%{?%s*\\([%a@]+)",
  "\\DeclareMathOperator%*?%s*%{?%s*\\([%a@]+)",
  "\\[nN]ewDocumentCommand%*?%s*%{?%s*\\([%a@]+)",
  "\\[rR]enewDocumentCommand%*?%s*%{?%s*\\([%a@]+)",
  "\\[pP]rovideDocumentCommand%*?%s*%{?%s*\\([%a@]+)",
  "\\DeclareDocumentCommand%*?%s*%{?%s*\\([%a@]+)",
  "\\[nN]ewExpandableDocumentCommand%*?%s*%{?%s*\\([%a@]+)",
  "\\DeclareExpandableDocumentCommand%*?%s*%{?%s*\\([%a@]+)",
  -- \def\foo / \gdef\foo / \xdef\foo / \let\foo
  "\\[gex]?def%s*\\([%a@]+)",
  "\\let%s*\\([%a@]+)",
}

local ENV_PATTERNS = {
  "\\[nN]ewenvironment%*?%s*%{?%s*([%a@*]+)",
  "\\[rR]enewenvironment%*?%s*%{?%s*([%a@*]+)",
  "\\[pP]rovideenvironment%*?%s*%{?%s*([%a@*]+)",
  "\\[nN]ewDocumentEnvironment%*?%s*%{?%s*([%a@*]+)",
  "\\[rR]enewDocumentEnvironment%*?%s*%{?%s*([%a@*]+)",
  "\\DeclareDocumentEnvironment%*?%s*%{?%s*([%a@*]+)",
}

local function strip_comments(line)
  -- 粗略去掉注释；\% 视为转义
  local i = 1
  while i <= #line do
    local c = line:sub(i, i)
    if c == "%" then
      local backslashes = 0
      local j = i - 1
      while j >= 1 and line:sub(j, j) == "\\" do
        backslashes = backslashes + 1
        j = j - 1
      end
      if backslashes % 2 == 0 then
        return line:sub(1, i - 1)
      end
    end
    i = i + 1
  end
  return line
end

local function parse_source(text, out, detail)
  if not text or text == "" then
    return
  end
  -- 去掉注释，避免把文档/注释里的示例命令当成真实定义
  local filtered = {}
  for line in text:gmatch("[^\r\n]*") do
    filtered[#filtered + 1] = strip_comments(line)
  end
  text = table.concat(filtered, "\n")
  for _, pat in ipairs(CMD_PATTERNS) do
    for name in text:gmatch(pat) do
      add_command(out, name, detail)
    end
  end
  for _, pat in ipairs(ENV_PATTERNS) do
    for name in text:gmatch(pat) do
      if name:match("^[A-Za-z*]+$") and out.envs[name] == nil then
        out.envs[name] = true
      end
    end
  end
end

local function parse_complete_file(path, out, seen, fallback_detail)
  if seen[path] then
    return
  end
  seen[path] = true
  local data = read_file(path)
  if not data then
    return
  end
  fallback_detail = fallback_detail or vim.fs.basename(path)
  local dir = vim.fs.dirname(path)
  local includes = {}
  for raw in data:gmatch("[^\r\n]+") do
    local inc = raw:match("^#include:%s*(%S+)")
    if inc then
      includes[#includes + 1] = inc
    elseif raw:match("^\\begin{") then
      local env = raw:match("^\\begin{([^}]+)}")
      if env then
        out.envs[env] = true
      end
    elseif raw:match("^[A-Za-z]") then
      local word, rest = raw:match("^(%S+)%s*(.-)$")
      word = word and word:gsub("%*$", "")
      if valid_command_name(word) then
        local detail = rest ~= "" and rest or fallback_detail
        if out.commands[word] == nil then
          out.commands[word] = detail
        end
      end
    end
  end
  for _, inc in ipairs(includes) do
    local inc_path = dir .. "/" .. inc
    if vim.fn.filereadable(inc_path) == 1 then
      parse_complete_file(inc_path, out, seen, inc)
    end
  end
end

local function find_package_file(name, kind)
  local ext = kind == "class" and ".cls" or ".sty"
  local filename = name .. ext
  local buf = vim.api.nvim_get_current_buf()
  local dir = vim.fs.dirname(vim.api.nvim_buf_get_name(buf))
  local paths = {}
  if dir and dir ~= "" then
    paths[#paths + 1] = dir
  end
  paths[#paths + 1] = vim.fn.getcwd()
  for _, path in ipairs(paths) do
    local found = vim.fs.find(filename, { path = path, upward = true })[1]
    if found then
      return found
    end
  end
  if vim.fn.executable("kpsewhich") == 1 then
    local out = vim.fn.systemlist({ "kpsewhich", filename })
    if vim.v.shell_error == 0 and out[1] and out[1] ~= "" then
      return out[1]
    end
  end
  return nil
end

local function load_package(name, kind)
  local cache_key = (kind == "class" and "cls:" or "sty:") .. name
  local cached = pkg_cache[cache_key]
  if cached then
    return cached
  end
  local out = { commands = {}, envs = {}, done = true }
  pkg_cache[cache_key] = out

  -- 1) 优先读取 vimtex 的宏包命令表（体积小、已整理好符号说明）
  local parsed_curated = false
  local dir = complete_dir()
  if dir then
    local candidates = {}
    if kind == "class" then
      candidates[#candidates + 1] = dir .. "/class-" .. name
    end
    candidates[#candidates + 1] = dir .. "/" .. name
    local seen = {}
    local fallback = name .. (kind == "class" and ".cls" or ".sty")
    for _, path in ipairs(candidates) do
      if vim.fn.filereadable(path) == 1 then
        parse_complete_file(path, out, seen, fallback)
        parsed_curated = true
      end
    end
  end

  -- 2) 命令表里没有该宏包时，扫描本机 .sty/.cls 源码里的 \newcommand / \NewDocumentCommand 等
  if not parsed_curated or next(out.commands) == nil then
    local path = find_package_file(name, kind)
    if path then
      local detail = vim.fs.basename(path)
      parse_source(read_file(path), out, detail)
    end
  end

  return out
end

local function collect_document_packages(buf)
  local count = math.min(vim.api.nvim_buf_line_count(buf), 500)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, count, false)
  local pkgs = {}
  local seen = {}

  local function add(name, kind)
    name = trim(name)
    -- 从 "pkg.sty" / "pkg.cls" 里去掉扩展名
    name = name:gsub("%.sty$", ""):gsub("%.cls$", "")
    if name ~= "" and not seen[name .. ":" .. kind] then
      seen[name .. ":" .. kind] = true
      pkgs[#pkgs + 1] = { name = name, kind = kind }
    end
  end

  local function add_lists(line, cmd, kind)
    for braced in line:gmatch("\\" .. cmd .. "%s*%b[]%s*(%b{})") do
      for p in braced:sub(2, -2):gmatch("[^,%s]+") do
        add(p, kind)
      end
    end
    for braced in line:gmatch("\\" .. cmd .. "%s*(%b{})") do
      for p in braced:sub(2, -2):gmatch("[^,%s]+") do
        add(p, kind)
      end
    end
  end

  local preamble = {}
  for _, raw in ipairs(lines) do
    local line = strip_comments(raw)
    if line:find("\\begin%s*{document}") then
      break
    end
    preamble[#preamble + 1] = line
    add_lists(line, "usepackage", "package")
    add_lists(line, "RequirePackage", "package")
    add_lists(line, "documentclass", "class")
    add_lists(line, "LoadClass", "class")
  end

  local commands = {}
  parse_source(table.concat(preamble, "\n"), { commands = commands, envs = {} }, "user-defined")
  return pkgs, commands
end

local function command_context(ctx)
  local line = ctx.line or ""
  local col = ctx.cursor and ctx.cursor[2] or 0
  if col <= 0 or col > #line then
    return nil
  end
  local i = col
  while i > 0 do
    local c = line:sub(i, i)
    if c:match("[A-Za-z@]") then
      i = i - 1
    else
      break
    end
  end
  if i < 1 or line:sub(i, i) ~= "\\" then
    return nil
  end
  local prefix = line:sub(i + 1, col)
  if prefix == "" then
    return nil
  end
  -- start_col 是 0-based byte 位置，即反斜杠后面第一个字母的位置
  return prefix, i
end

---@param ctx blink.cmp.Context
---@param items blink.cmp.CompletionItem[]
---@return blink.cmp.CompletionItem[]
function M.augment(ctx, items)
  local buf = ctx.bufnr or vim.api.nvim_get_current_buf()
  local ft = vim.bo[buf].filetype
  if ft ~= "tex" and ft ~= "plaintex" then
    return items
  end
  local ok, prefix, start_col = pcall(function()
    local p, s = command_context(ctx)
    return p, s
  end)
  if not ok or not prefix or not start_col then
    return items
  end

  local existing = {}
  for _, it in ipairs(items) do
    local label = it.label or it.insertText or ""
    if type(label) == "string" then
      label = label:gsub("^\\", "")
      existing[label] = true
    end
  end

  local candidates = {}
  local lower_prefix = prefix:lower()

  local function add_candidate(name, detail)
    if existing[name] or candidates[name] ~= nil then
      return
    end
    if name:lower():sub(1, #lower_prefix) == lower_prefix then
      candidates[name] = detail or true
    end
  end

  local ok_pkgs, pkgs, local_cmds = pcall(collect_document_packages, buf)
  if ok_pkgs then
    for name, detail in pairs(local_cmds) do
      add_candidate(name, detail)
    end
    for _, pkg in ipairs(pkgs or {}) do
      local ok_pkg, info = pcall(load_package, pkg.name, pkg.kind)
      if ok_pkg and info then
        for name, detail in pairs(info.commands) do
          add_candidate(name, detail)
        end
      end
    end
  end

  local names = {}
  for name in pairs(candidates) do
    names[#names + 1] = name
  end
  table.sort(names)

  local row0 = ctx.cursor[1] - 1
  local end_col = ctx.cursor[2]
  local added = 0
  for _, name in ipairs(names) do
    if added >= 150 then
      break
    end
    local detail = candidates[name]
    local item = {
      label = name,
      kind = 3, -- Function，与 texlab 的命令 kind 保持一致
      detail = type(detail) == "string" and detail or nil,
      sortText = "0",
      -- 手动构造的 LSP 项需要补齐 blink 元数据，否则 ghost_text 预览会因
      -- cursor_column 为 nil 在 compensate_for_cursor_movement 里报错。
      -- score_offset 与 blink.lua 里 lsp provider 的 boost 保持一致。
      cursor_column = end_col,
      score_offset = 10,
      source_id = "lsp",
      source_name = "LSP",
      textEdit = {
        range = {
          start = { line = row0, character = start_col },
          ["end"] = { line = row0, character = end_col },
        },
        newText = name,
      },
    }
    items[#items + 1] = item
    added = added + 1
  end

  return items
end

return M
