-- arkvim/run.lua — 终端、编译运行、当前文件目录解析
local M = {}

local function notify(msg, lvl)
  vim.notify(msg, lvl or vim.log.levels.INFO)
end

function M.detect_shell()
  return vim.fn.executable("zsh") == 1 and "zsh"
    or vim.fn.executable("fish") == 1 and "fish"
    or vim.fn.executable("bash") == 1 and "bash"
    or vim.o.shell
end

---进入 nvim 时的初始工作目录
function M.initial_cwd()
  local dir = vim.g.arkvim_initial_cwd
  if type(dir) == "string" and dir ~= "" then
    return dir
  end
  return vim.fn.getcwd()
end

---当前 buffer 所在目录；无文件名（如 Runoob 阅读页 / 新建空 buffer）时回退到启动目录
function M.current_dir()
  local file = vim.fn.expand("%:p")
  if type(file) == "string" and file ~= "" then
    local dir = vim.fn.fnamemodify(file, ":h")
    if dir ~= "" then
      return dir
    end
  end
  return M.initial_cwd()
end

local function mac_temp_script(lines)
  local tmp = vim.fn.tempname() .. ".command"
  vim.fn.writefile(lines, tmp)
  vim.fn.setfperm(tmp, "rwxr-xr-x")
  vim.fn.jobstart({ "open", tmp }, { detach = true })
end

local function detect_current_terminal()
  local tp = os.getenv("TERM_PROGRAM")
  if tp and tp ~= "" then return tp:lower() end
  if os.getenv("TMUX") then return "tmux" end
  if os.getenv("STY") then return "screen" end
  local ok, stat = pcall(function()
    local status = vim.fn.readfile("/proc/self/status")
    for _, line in ipairs(status) do
      local ppid = line:match("^PPid:%s*(%d+)")
      if ppid then
        local comm = vim.fn.readfile("/proc/" .. ppid .. "/comm")
        if comm and #comm > 0 then
          return comm[1]:lower():gsub("%s+", "")
        end
      end
    end
    return nil
  end)
  if ok and stat then return stat end
  return nil
end

function M.open_external_terminal(dir)
  local cur = detect_current_terminal()
  local shell = M.detect_shell()
  if cur == "tmux" then
    vim.fn.jobstart({ "tmux", "split-window", "-c", dir, "-l", "40%" }, { detach = true })
    return
  end
  if cur == "screen" then
    vim.fn.jobstart({ "screen", "-S", "arkvim-" .. vim.fn.tempname():sub(-6), "-d", "-m", "-r" }, { detach = true })
    return
  end
  if vim.fn.has("win32") == 1 or (cur and cur:find("windows%-terminal")) then
    if cur and cur:find("powershell") then
      vim.fn.jobstart({ "powershell", "-NoExit", "-Command", "Set-Location '" .. dir .. "'" }, { detach = true })
      return
    end
    if cur and cur:find("cmd") then
      vim.fn.jobstart({ "cmd", "/K", "cd /d " .. dir }, { detach = true })
      return
    end
    if cur and cur:find("git%-bash") then
      vim.fn.jobstart({ "bash", "--login", "-c", "cd " .. vim.fn.shellescape(dir) .. " && exec " .. shell }, { detach = true })
      return
    end
    if vim.fn.executable("wt") == 1 then
      vim.fn.jobstart({ "wt", "-d", dir }, { detach = true })
      return
    end
    vim.fn.jobstart({ "powershell", "-NoExit", "-Command", "Set-Location '" .. dir .. "'" }, { detach = true })
    return
  end
  if vim.fn.has("mac") == 1 then
    if cur == "iterm" or cur == "iterm2" then
      mac_temp_script({ "cd " .. vim.fn.shellescape(dir), "exec " .. shell })
      return
    end
    if cur and cur:find("apple%-terminal") then
      mac_temp_script({ "cd " .. vim.fn.shellescape(dir), "exec " .. shell })
      return
    end
    if vim.fn.executable("iterm2") == 1 then
      vim.fn.jobstart({ "iterm2", "--open-in", dir }, { detach = true })
      return
    end
    mac_temp_script({ "cd " .. vim.fn.shellescape(dir), "exec " .. shell })
    return
  end
  local term_cmds = {
    ["kitty"] = { "kitty", "--directory", dir },
    ["alacritty"] = { "alacritty", "--working-directory", dir },
    ["wezterm"] = { "wezterm", "start", "--cwd", dir },
    ["foot"] = { "foot", "--working-directory", dir },
    ["st"] = { "st", "-e", "cd", dir, "&&", shell },
    ["urxvt"] = { "urxvt", "-cd", dir },
    ["xterm"] = { "xterm", "-e", "cd " .. vim.fn.shellescape(dir) .. " && " .. shell },
    ["terminator"] = { "terminator", "--working-directory", dir },
    ["tilix"] = { "tilix", "--working-directory", dir },
    ["lxterminal"] = { "lxterminal", "--working-directory=" .. dir },
    ["xfce4-terminal"] = { "xfce4-terminal", "--working-directory=" .. dir },
    ["gnome-terminal"] = { "gnome-terminal", "--working-directory=" .. dir },
    ["konsole"] = { "konsole", "--workdir", dir },
  }
  if cur and term_cmds[cur] then
    vim.fn.jobstart(term_cmds[cur], { detach = true })
    return
  end
  local fallbacks = {
    { "kitty", { "kitty", "--directory", dir } },
    { "alacritty", { "alacritty", "--working-directory", dir } },
    { "wezterm", { "wezterm", "start", "--cwd", dir } },
    { "foot", { "foot", "--working-directory", dir } },
    { "gnome-terminal", { "gnome-terminal", "--working-directory=" .. dir } },
    { "konsole", { "konsole", "--workdir", dir } },
    { "xfce4-terminal", { "xfce4-terminal", "--working-directory=" .. dir } },
    { "lxterminal", { "lxterminal", "--working-directory=" .. dir } },
    { "xterm", { "xterm", "-e", shell } },
    { "x-terminal-emulator", { "x-terminal-emulator" } },
  }
  for _, t in ipairs(fallbacks) do
    if vim.fn.executable(t[1]) == 1 then
      vim.fn.jobstart(t[2], { detach = true })
      return
    end
  end
  notify("找不到可用的终端模拟器", vim.log.levels.WARN)
end

function M.terminal_cmd()
  local rc = vim.fn.stdpath("config") .. "/lua/arkvim/simple_bashrc.sh"
  if vim.fn.executable("bash") == 1 then
    return { "bash", "--noprofile", "--rcfile", rc, "-i" }
  end
  return nil
end

---底部终端（当前文件目录 / 无文件时启动目录）
function M.terminal_bottom(opts)
  opts = opts or {}
  local dir = opts.dir or M.current_dir()
  if not Snacks then
    notify("Snacks 未加载，无法打开终端", vim.log.levels.WARN)
    return
  end
  return Snacks.terminal(M.terminal_cmd(), {
    cwd = dir,
    win = {
      position = "bottom",
      height = opts.height or 0.25,
    },
  })
end

local float_term
---居中大终端（隐藏再打开保留内容）
function M.terminal_float(opts)
  opts = opts or {}
  if not Snacks then
    notify("Snacks 未加载，无法打开终端", vim.log.levels.WARN)
    return
  end
  if float_term and float_term:buf_valid() then
    return float_term:toggle()
  end
  local dir = opts.dir or M.current_dir()
  float_term = Snacks.terminal(M.terminal_cmd(), {
    cwd = dir,
    win = {
      position = "float",
      width = 0.92,
      height = 0.86,
      border = "rounded",
      backdrop = 20,
      wo = { winbar = "" },
    },
  })
  return float_term
end

function M.external_terminal()
  M.open_external_terminal(M.current_dir())
end

local function cangjie_bin(name)
  if vim.fn.executable(name) == 1 then return name end
  local p = vim.fn.expand("~/.local/share/cangjie/wrappers/" .. name)
  if vim.fn.executable(p) == 1 then return p end
  return nil
end

function M.compile_cmd(file, dir)
  local base = vim.fn.fnamemodify(file, ":t:r")
  local ext = string.lower(vim.fn.fnamemodify(file, ":e"))
  local sys = require("arkvim.os")

  if ext == "c" then
    local cc = vim.fn.executable("gcc") == 1 and "gcc"
      or vim.fn.executable("clang") == 1 and "clang"
    if cc then
      local out = base .. sys.exe_suffix()
      local run = sys.is_win and (".\\" .. out) or ("./" .. base)
      return string.format("%s -Wall -o %s %s && %s", cc,
        vim.fn.shellescape(out), vim.fn.shellescape(file), vim.fn.shellescape(run))
    end
    return "echo '错误: 未找到 C 编译器 (gcc/clang)'"
  end
  if ext == "cpp" or ext == "cc" or ext == "cxx" then
    local cpp = vim.fn.executable("g++") == 1 and "g++"
      or vim.fn.executable("clang++") == 1 and "clang++"
    if cpp then
      local out = base .. sys.exe_suffix()
      local run = sys.is_win and (".\\" .. out) or ("./" .. base)
      return string.format("%s -std=c++23 -Wall -o %s %s && %s", cpp,
        vim.fn.shellescape(out), vim.fn.shellescape(file), vim.fn.shellescape(run))
    end
    return "echo '错误: 未找到 C++ 编译器 (g++/clang++)'"
  end
  if ext == "java" then
    if vim.fn.executable("javac") == 1 then
      return string.format("javac %s && java -cp %s %s",
        vim.fn.shellescape(file), vim.fn.shellescape(dir), vim.fn.shellescape(base))
    end
    return "echo '错误: 未找到 Java 编译器 (javac)'"
  end
  if ext == "rs" then
    if vim.fn.executable("rustc") == 1 then
      local out = base .. sys.exe_suffix()
      local run = sys.is_win and (".\\" .. out) or ("./" .. base)
      return string.format("rustc %s -o %s && %s",
        vim.fn.shellescape(file), vim.fn.shellescape(out), vim.fn.shellescape(run))
    end
    return "echo '错误: 未找到 Rust 编译器 (rustc)'"
  end
  if ext == "go" then
    if vim.fn.executable("go") == 1 then
      return string.format("go run %s", vim.fn.shellescape(file))
    end
    return "echo '错误: 未找到 Go 编译器 (go)'"
  end
  if ext == "zig" then
    if vim.fn.executable("zig") == 1 then
      return string.format("zig run %s", vim.fn.shellescape(file))
    end
    return "echo '错误: 未找到 Zig 编译器 (zig)'"
  end
  if ext == "cs" then
    if vim.fn.executable("mcs") == 1 then
      return string.format("mcs %s && mono %s.exe",
        vim.fn.shellescape(file), vim.fn.shellescape(base))
    end
    return "echo '错误: 未找到 C# 编译器 (mcs)'"
  end
  if ext == "el" then
    if vim.fn.executable("emacs") == 1 then
      return string.format("emacs --script %s", vim.fn.shellescape(file))
    end
    return "echo '错误: 未找到 Emacs (emacs)'"
  end
  if ext == "cj" then
    local cjpm = cangjie_bin("cjpm")
    local cjc = cangjie_bin("cjc")
    if cjpm then
      local marker = vim.fs.find("cjpm.toml", { upward = true, path = dir })[1]
      if marker then
        local root = vim.fs.dirname(marker)
        return string.format("cd %s && %s run", vim.fn.shellescape(root), vim.fn.shellescape(cjpm))
      end
    end
    if cjc then
      local out = base .. sys.exe_suffix()
      local run = sys.is_win and (".\\" .. out) or ("./" .. base)
      return string.format("%s --set-runtime-rpath %s -o %s && %s",
        vim.fn.shellescape(cjc), vim.fn.shellescape(file), vim.fn.shellescape(out), vim.fn.shellescape(run))
    end
    return "echo '错误: 未找到仓颉工具链 (cjpm/cjc)，请先安装 Cangjie SDK'"
  end
  if ext == "py" then
    if vim.fn.executable("python3") == 1 then
      return string.format("python3 -u %s", vim.fn.shellescape(file))
    end
    return "echo '错误: 未找到 python3'"
  end
  if ext == "html" then
    require("arkvim.os").open(file)
    vim.notify("浏览器中打开: " .. file)
    return nil, true
  end
  return "echo '不支持编译该文件类型: " .. ext .. "'"
end

---编译并运行指定文件（底部终端）
function M.compile_file(path)
  if type(path) ~= "string" or vim.trim(path) == "" then
    notify("当前 buffer 没有文件，请先打开或新建代码文件", vim.log.levels.WARN)
    return
  end
  local file = vim.fn.fnamemodify(vim.fn.expand(path), ":p")
  if vim.fn.filereadable(file) ~= 1 then
    notify("文件不存在: " .. file, vim.log.levels.WARN)
    return
  end
  local dir = vim.fn.fnamemodify(file, ":h")
  local cmd, is_html = M.compile_cmd(file, dir)
  if is_html then return end
  local sys = require("arkvim.os")
  if sys.is_win then
    Snacks.terminal({ "cmd.exe", "/c", cmd .. " & echo. & pause" }, {
      cwd = dir,
      win = { position = "bottom", height = 0.25 },
    })
    return
  end
  local shell = M.detect_shell()
  Snacks.terminal({ shell, "-c", string.format("clear && %s; echo; echo '按 Enter 退出'; read", cmd) }, {
    cwd = dir,
    win = { position = "bottom", height = 0.25 },
  })
end

---编译并运行当前文件（底部终端）
function M.compile_current()
  local file = vim.fn.expand("%:p")
  if file == "" then
    notify("当前 buffer 没有文件，请先打开或新建代码文件", vim.log.levels.WARN)
    return
  end
  M.compile_file(file)
end

local function detect_terminal()
  local function has_env(name)
    local v = vim.fn.getenv(name)
    return v ~= vim.NIL and v ~= ""
  end
  if has_env("KITTY_WINDOW_ID") or has_env("KITTY_LISTEN_ON") then return "kitty" end
  if has_env("KONSOLE_VERSION") then return "konsole" end
  local term = vim.fn.getenv("TERM")
  if type(term) == "string" and term:match("^foot") then return "foot" end
  return nil
end

---编译并运行当前文件（外部浮动终端窗口）
function M.compile_external()
  local file = vim.fn.expand("%:p")
  if file == "" then
    notify("当前 buffer 没有文件，请先打开或新建代码文件", vim.log.levels.WARN)
    return
  end
  local dir = vim.fn.fnamemodify(file, ":h")
  local cmd, is_html = M.compile_cmd(file, dir)
  if is_html then return end
  if vim.fn.has("win32") == 1 then
    vim.fn.jobstart({ "cmd.exe", "/c", "start", "编译运行", "cmd.exe", "/k", cmd }, { detach = true, cwd = dir })
    return
  end
  local shell = M.detect_shell()
  local full = string.format("cd %s && clear && %s; echo; echo '按 Enter 退出'; read",
    vim.fn.shellescape(dir), cmd)
  local term = detect_terminal()
  if term == "kitty" and vim.fn.executable("kitty") == 1 then
    local env = vim.fn.environ()
    env["KITTY_LISTEN_ON"] = nil
    vim.fn.jobstart({ "kitty", "--class", "nvim-float-term", "--title", "编译运行",
      "--directory", dir, shell, "-c", full }, { detach = true, env = env })
    return
  end
  if term == "konsole" and vim.fn.executable("konsole") == 1 then
    local set_title = string.format("printf '\\033]0;%s\\007'", "编译运行")
    vim.fn.jobstart({ "konsole", "--workdir", dir, "-e", shell, "-c",
      set_title .. " && " .. full }, { detach = true })
    return
  end
  if term == "foot" and vim.fn.executable("foot") == 1 then
    vim.fn.jobstart({ "foot", "--app-id", "nvim-float-term", "--title", "编译运行",
      "--working-directory", dir, shell, "-c", full }, { detach = true })
    return
  end
  notify("无法识别终端模拟器（支持 kitty/konsole/foot），请在其中运行 nvim", vim.log.levels.WARN)
end

return M
