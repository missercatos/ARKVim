-- ARKVIM scaffold: framework-oriented project generator
-- Pick a framework -> type a name -> project skeleton is created.
--     <leader>pc   (see lua/config/keymaps.lua)
--
-- 模板按语言拆在 lua/arkvim/scaffold/<lang>.lua，这里只做注册表 + 选择窗口 + 生成。
-- 缺依赖时用原生 vim.notify 提示（noice/nvim-notify 特效会自动接管），不阻塞生成。

local util = require("arkvim.scaffold.util")
local notify = util.notify
local _log = vim.log.levels

local M = {}

-- ---------------------------------------------------------------------------
-- 汇总各语言模块的模板
-- ---------------------------------------------------------------------------

local MODULES = {
  "java", "kotlin", "cpp", "go", "rust",
  "python", "ruby", "php", "dart", "web",
  "systems", "scripting", "cangjie", "devops",
}

M.frameworks = {}

for _, mod in ipairs(MODULES) do
  local ok, m = pcall(require, "arkvim.scaffold." .. mod)
  if ok and type(m) == "table" and m.frameworks then
    vim.list_extend(M.frameworks, m.frameworks)
  else
    vim.notify("scaffold 模块加载失败: " .. mod .. " (" .. tostring(m) .. ")", _log.WARN)
  end
end

--- 某个模板的依赖是否齐全
function M.has_deps(fw)
  return util.has(fw.requires)
end

-- ---------------------------------------------------------------------------
-- 选择窗口（Snacks picker：直接输入筛选，Tab 进入导航，j/k 上下选择）
-- ---------------------------------------------------------------------------

local LANG_ORDER = {
  java = 1, kotlin = 2, scala = 3, c = 4, cpp = 5,
  go = 7, rust = 8, cangjie = 8.5, zig = 9, nim = 10, crystal = 11, d = 12,
  python = 13, ruby = 14, php = 15, perl = 16, lua = 17,
  javascript = 18, typescript = 19,
  haskell = 20, ocaml = 21, lisp = 22, scheme = 23, elisp = 24, racket = 25,
  erlang = 26, elixir = 27, clojure = 28, julia = 29, swift = 30,
  dart = 31, bash = 32, nix = 33, solidity = 34,
  css = 35, html = 36, devops = 37,
}

local function sort_frameworks()
  table.sort(M.frameworks, function(a, b)
    local la = LANG_ORDER[a.lang] or 99
    local lb = LANG_ORDER[b.lang] or 99
    if la ~= lb then return la < lb end
    return a.label < b.label
  end)
end

--- 依赖齐不齐的标记
local function dep_mark(fw)
  if M.has_deps(fw) then
    return ""
  end
  return "  ⚠ 缺依赖"
end

local function framework_picker(callback)
  sort_frameworks()
  local items = {}
  for _, fw in ipairs(M.frameworks) do
    items[#items + 1] = {
      text = fw.label .. "  [" .. fw.lang .. "]" .. dep_mark(fw),
      framework = fw,
    }
  end

  Snacks.picker.pick({
    source = "arkvim_scaffold",
    title = "选择构建框架",
    items = items,
    preview = "none",
    layout = { preview = false },
    format = function(item)
      local fw = item.framework
      local ret = {
        { fw.label, "SnacksPickerFile" },
        { "  [" .. fw.lang .. "]", "Comment" },
      }
      if not M.has_deps(fw) then
        ret[#ret + 1] = { "  ⚠ 缺依赖", "DiagnosticWarn" }
      end
      return ret
    end,
    confirm = function(picker, item)
      if not item or not item.framework then
        return
      end
      local chosen = item.framework
      picker:close()
      vim.schedule(function()
        callback(chosen)
      end)
    end,
  })
end

-- ---------------------------------------------------------------------------
-- entry point
-- ---------------------------------------------------------------------------

function M.create()
  framework_picker(function(framework)
    local base = vim.fn.getcwd()
    local name = vim.fn.input("项目名 (在 " .. vim.fn.fnamemodify(base, ":~") .. "): ",
      vim.fn.fnamemodify(base, ":t"))
    local ok = M.generate(framework, name, base)
    if ok then
      -- 生成完保持工作目录不变，方便继续平级创建下一个
      require("arkvim.dirs").remember_workspace(base)
      M.open_main(framework, name, base)
    end
  end)
end

--- 生成项目（可单独调用，便于测试/脚本化）
---@param framework table  M.frameworks 里的一项
---@param name string 项目名
---@param base? string 创建在哪个目录下（默认 cwd）
---@return boolean ok, string? msg
function M.generate(framework, name, base)
  base = base or vim.fn.getcwd()
  name = tostring(name or ""):gsub("%s+", "-")
  if name == "" then
    name = "myapp"
  end
  local target = base .. "/" .. name
  if vim.fn.isdirectory(target) == 1 or vim.fn.filereadable(target) == 1 then
    notify("已存在同名文件/目录: " .. target, _log.ERROR)
    return false
  end

  -- 依赖检查：缺了用原生通知提示，但继续生成骨架
  util.check(framework.requires, framework.label)

  util.mkdir_p(target)
  local ok, res = pcall(framework.gen, target, name)
  if not ok then
    notify("生成失败: " .. tostring(res), _log.ERROR)
    vim.fn.system({ "rm", "-rf", target })
    return false
  end

  local main = framework.main
  if type(main) == "function" then
    main = main(name)
  end
  main = main or ""

  M.save_metadata(target, {
    lang = framework.lang,
    label = framework.label,
    main = main,
    workspace = base,
  })
  vim.g.arkvim_project_main = main

  -- 关键：不 cd 进新项目。
  -- 这样可以在同一个工作区里平级创建多个框架（不会套娃），
  -- 文件树也停在工作区、能看到所有项目。
  -- 想进去用 <leader>pE / :ArkCd；想回工作区用 <leader>pw / :ArkCd -
  notify(string.format("%s\n%s\n工作区保持: %s\n(<leader>pE 进入项目 · <leader>pu 上一级)",
    target, res, vim.fn.fnamemodify(base, ":~")))

  return true, res
end

--- 打开生成好的主文件（配合 M.generate 使用）
function M.open_main(framework, name, base)
  local main = framework.main
  if type(main) == "function" then
    main = main(name)
  end
  main = main or ""
  if main ~= "" then
    pcall(vim.cmd, "edit " .. vim.fn.fnameescape((base or vim.fn.getcwd()) .. "/" .. main))
  end
end

--- Save project metadata to stdpath("state")/arkvim/projects.json
function M.save_metadata(root, data)
  local dir = vim.fn.stdpath("state") .. "/arkvim"
  vim.fn.mkdir(dir, "p")
  local file = dir .. "/projects.json"
  local db = {}
  if vim.fn.filereadable(file) == 1 then
    local ok, decoded = pcall(vim.fn.json_decode, vim.fn.readfile(file))
    if ok and type(decoded) == "table" then db = decoded end
  end
  db[root] = data
  vim.fn.writefile({ vim.fn.json_encode(db) }, file)
end

--- Load project metadata (returns table or nil)
function M.load_metadata(root)
  local file = vim.fn.stdpath("state") .. "/arkvim/projects.json"
  if vim.fn.filereadable(file) == 0 then return nil end
  local ok, db = pcall(vim.fn.json_decode, vim.fn.readfile(file))
  if not ok or type(db) ~= "table" then return nil end
  return db[root]
end

return M
