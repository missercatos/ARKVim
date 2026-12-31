local keymap = vim.keymap

local function map(mode, lhs, rhs, opts)
  local keys = { noremap = true, silent = true }
  if opts then
    keys = vim.tbl_extend("force", keys, opts)
  end
  keymap.set(mode, lhs, rhs, keys)
end

local run = require("arkvim.run")

-- 底部终端：当前文件所在目录；无文件（如阅读页/初始空 buffer）使用进入 nvim 时的目录
map("n", "<leader>ft", function()
  run.terminal_bottom()
end, { desc = "Terminal below" })

-- 外部终端（自动检测当前终端类型，开同类型新窗口）
map("n", "<leader>fT", function()
  run.external_terminal()
end, { desc = "Terminal (external)" })

-- 大终端：居中浮窗，隐藏后再打开保留命令与输出
map("n", "<leader>fq", function()
  run.terminal_float()
end, { desc = "Big centered terminal" })

-- 编译并运行（底部终端 / 新开外部浮动终端窗口）
map("n", "<leader>k", function()
  run.compile_current()
end, { desc = "Compile & run" })

map("n", "<leader>K", function()
  run.compile_external()
end, { desc = "Compile & run (floating terminal window)" })

-- Terminal mode: Ctrl+HJKL window navigation
map("t", "<C-h>", "<C-\\><C-n><C-w>h", { desc = "Terminal: move left" })
map("t", "<C-j>", "<C-\\><C-n><C-w>j", { desc = "Terminal: move down" })
map("t", "<C-k>", "<C-\\><C-n><C-w>k", { desc = "Terminal: move up" })
map("t", "<C-l>", "<C-\\><C-n><C-w>l", { desc = "Terminal: move right" })

-- One-key project scaffold: pick language -> framework -> name,
-- the skeleton is created under the current directory.
--   Java: Spring Boot / plain | C,C++: CMake | Go: go module
--   Rust: cargo | Python: package/FastAPI | DevOps: docker compose
map("n", "<leader>pc", function()
  require("arkvim.scaffold").create()
end, { desc = "Scaffold project" })

-- New file (simple: just create and open)
map("n", "<leader>a", function()
  local name = vim.fn.input("新建文件名: ")
  if name == "" then
    return
  end
  local dir = vim.fn.expand("%:p:h")
  if dir == "" then
    dir = vim.fn.getcwd()
  end
  local path = dir .. "/" .. name
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  vim.cmd("edit " .. vim.fn.fnameescape(path))
end, { desc = "New file" })

-- Docker / Compose quick actions (bottom built-in terminal)
-- helpers: lua/arkvim/devops.lua
local devops_actions = {
  { "<leader>Dp", function(d) d.compose("ps") end, "Compose: ps" },
  { "<leader>Du", function(d) d.compose("up -d --build") end, "Compose: up -d --build" },
  { "<leader>Dd", function(d) d.compose("down") end, "Compose: down" },
  { "<leader>Db", function(d) d.compose("build") end, "Compose: build" },
  { "<leader>Dl", function(d) d.compose("logs -f --tail 200", true) end, "Compose: logs -f" },
  { "<leader>Ds", function(d) d.run("docker ps -a") end, "Docker: ps" },
  { "<leader>Di", function(d) d.run("docker images") end, "Docker: images" },
  { "<leader>Dx", function(d) d.compose_exec() end, "Compose: exec" },
}
for _, a in ipairs(devops_actions) do
  local fn = a[2]
  map("n", a[1], function()
    fn(require("arkvim.devops"))
  end, { desc = a[3] })
end

-- UI toggle: 光标拖影（实现在 arkvim/smear.lua，注册于 VeryLazy）
-- 这里不再重复注册，避免覆盖 :ArkTrail 的逻辑

-- Capability hub
map("n", "<leader>Xh", function()
  require("arkvim.hints").open()
end, { desc = "Capability hub" })

-- Alt+j/k：交给 vim-visual-multi 加光标；LazyVim 原来的整行上下移动改到 Alt+Shift+j/k
pcall(vim.keymap.del, "n", "<A-j>")
pcall(vim.keymap.del, "n", "<A-k>")
map("n", "<A-j>", "<Plug>(VM-Add-Cursor-Down)", { desc = "加光标（下）", silent = true, nowait = true })
map("n", "<A-k>", "<Plug>(VM-Add-Cursor-Up)", { desc = "加光标（上）", silent = true, nowait = true })
map("n", "<A-J>", "<cmd>execute 'move .+' . v:count1<cr>==", { desc = "Move Down" })
map("n", "<A-K>", "<cmd>execute 'move .-' . (v:count1 + 1)<cr>==", { desc = "Move Up" })

-- which-key group registrations for new keymaps (v3 API: add + group)
local ok_wk, wk = pcall(require, "which-key")
if ok_wk then
  wk.add({
    { "<leader>B", group = "+build" },
    { "<leader>G", group = "+Git (gh)" },
    { "<leader>R", group = "+REST" },
    { "<leader>j", group = "+Jupyter" },
    { "<leader>X", group = "+production" },
    { "<leader>A", group = "+AI" },
  })
end

