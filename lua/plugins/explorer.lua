-- File-tree (Snacks explorer, <space>e) key tweaks
-- Delete: <space>fd | `d` removed to avoid conflict with <space>d (DAP).
-- `a`: single file/dir (relative to cursor)
-- `A`: multi-file batch create (one path per line, relative to cwd)

local function get_explorer_picker()
  local pickers = Snacks.picker.get({ source = "explorer" })
  return pickers and pickers[1]
end

local function picker_for_input_win(win)
  local ok, pickers = pcall(function()
    return Snacks.picker.get()
  end)
  if not ok then
    return nil
  end
  for _, picker in ipairs(pickers) do
    if picker.input and picker.input.win and picker.input.win.buf == win.buf then
      return picker
    end
  end
end

local function picker_nav_reset_autocmd(win)
  local buf = win.buf
  if vim.b[buf].arkvim_picker_nav_bound then
    return
  end
  vim.b[buf].arkvim_picker_nav_bound = true
  local grp = vim.api.nvim_create_augroup("arkvim_picker_nav_" .. buf, { clear = true })
  vim.api.nvim_create_autocmd({ "TextChangedI", "TextChanged", "InsertLeave" }, {
    group = grp,
    buffer = buf,
    callback = function()
      vim.b[buf].arkvim_picker_nav = false
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = grp,
    buffer = buf,
    once = true,
    callback = function()
      pcall(vim.api.nvim_del_augroup_by_id, grp)
    end,
  })
end

local function picker_nav_move(win, dir)
  local mode = vim.api.nvim_get_mode().mode:sub(1, 1)
  if mode == "i" and not vim.b[win.buf].arkvim_picker_nav then
    return dir > 0 and "j" or "k"
  end
  local picker = picker_for_input_win(win)
  if picker then
    local actions = require("snacks.picker.actions")
    if dir > 0 then
      actions.list_down(picker)
    else
      actions.list_up(picker)
    end
  end
  return ""
end

local function create_batch_win(cwd)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "arkvim-batch-create"

  local width = math.min(60, vim.o.columns - 4)
  local height = 12
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = math.floor((vim.o.lines - height) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    style = "minimal",
    border = "rounded",
  })

  local header = {
    "# 输入文件/目录路径，每行一个",
    "# 结尾带 / 创建目录，否则创建文件",
    "# 相对于: " .. cwd,
    "#",
  }
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, header)
  vim.api.nvim_win_set_cursor(win, { #header, 0 })
  vim.cmd("startinsert")

  return buf, win
end

local function resize_win(win, buf)
  if not vim.api.nvim_win_is_valid(win) then return end
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local max_w = 0
  for _, l in ipairs(lines) do
    max_w = math.max(max_w, #l)
  end
  local new_w = math.min(math.max(max_w + 4, 40), vim.o.columns - 4)
  local new_h = math.min(#lines + 2, vim.o.lines - 4)
  vim.api.nvim_win_set_config(win, {
    relative = "editor",
    width = new_w,
    height = new_h,
    row = math.floor((vim.o.lines - new_h) / 2),
    col = math.floor((vim.o.columns - new_w) / 2),
  })
end

return {
  {
    "folke/snacks.nvim",
    opts = function(_, opts)
      opts.picker = vim.tbl_deep_extend("force", opts.picker or {}, {
        win = {
          input = {
            keys = {
              -- Tab 进入候选导航模式：不改输入、不改多选状态；之后 j/k 上下选择
              ["<Tab>"] = {
                function(win)
                  picker_nav_reset_autocmd(win)
                  vim.b[win.buf].arkvim_picker_nav = true
                  return ""
                end,
                mode = { "i", "n" },
                expr = true,
                desc = "列表选择模式 (j/k 上下选择)",
              },
              -- 未进入导航模式时，输入模式下 j/k 仍正常输入字母
              ["j"] = {
                function(win)
                  return picker_nav_move(win, 1)
                end,
                mode = { "i", "n" },
                expr = true,
                desc = "列表下一项",
              },
              ["k"] = {
                function(win)
                  return picker_nav_move(win, -1)
                end,
                mode = { "i", "n" },
                expr = true,
                desc = "列表上一项",
              },
            },
          },
        },
        sources = {
          explorer = {
            win = {
              list = {
                keys = {
                  ["<leader>fd"] = "explorer_del",
                  ["d"] = false,
                  -- 回上一级（<BS> 是 snacks 默认，再加个 vim-vinegar 风格的 -，和 oil 一致）
                  ["-"] = "explorer_up",

                  ["a"] = function(_win)
                    local picker = get_explorer_picker()
                    if not picker then return end
                    local Actions = require("snacks.explorer.actions")
                    local Tree = require("snacks.explorer.tree")
                    local base = picker:dir()

                    local name = vim.fn.input("新建 (" .. vim.fn.fnamemodify(base, ":t") .. "/): ")
                    if not name or name == "" then return end

                    local path
                    if name:sub(1, 1) == "/" then
                      path = vim.fn.fnamemodify(picker:cwd() .. name, ":p")
                    else
                      path = base .. "/" .. name
                    end

                    if name:sub(-1) == "/" then
                      vim.fn.mkdir(path, "p")
                    else
                      vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
                      if vim.fn.filereadable(path) == 0 then
                        io.open(path, "w"):close()
                      end
                    end

                    Tree:open(vim.fn.fnamemodify(path, ":h"))
                    Tree:refresh(vim.fn.fnamemodify(path, ":h"))
                    Actions.update(picker, { target = path })
                  end,

                  ["A"] = function(_win)
                    local picker = get_explorer_picker()
                    if not picker then return end
                    local Actions = require("snacks.explorer.actions")
                    local Tree = require("snacks.explorer.tree")
                    local cwd = picker:cwd()

                    local buf, win = create_batch_win(cwd)

                    local function do_confirm()
                      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
                      local created = 0
                      local last_path = nil
                      for _, line in ipairs(lines) do
                        line = line:match("^%s*(.-)%s*$")
                        if line ~= "" and line:sub(1, 1) ~= "#" then
                          local path = cwd .. "/" .. line
                          if line:sub(-1) == "/" then
                            vim.fn.mkdir(path, "p")
                          else
                            vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
                            if vim.fn.filereadable(path) == 0 then
                              io.open(path, "w"):close()
                            end
                          end
                          last_path = path
                          created = created + 1
                        end
                      end
                      if vim.api.nvim_win_is_valid(win) then
                        vim.api.nvim_win_close(win, true)
                      end
                      if created > 0 then
                        pcall(function()
                          Tree:open(vim.fn.fnamemodify(last_path, ":h"))
                          Tree:refresh(vim.fn.fnamemodify(last_path, ":h"))
                          Actions.update(picker, { target = last_path })
                        end)
                        vim.notify("已创建 " .. created .. " 个项目")
                      end
                    end

                    local function do_cancel()
                      if vim.api.nvim_win_is_valid(win) then
                        vim.api.nvim_win_close(win, true)
                      end
                    end

                    local km = { buffer = buf, silent = true, nowait = true, noremap = true }

                    -- === Insert mode (editing) ===
                    vim.keymap.set("i", "<Esc>", function()
                      vim.cmd("stopinsert")
                    end, km)
                    vim.keymap.set("i", "<C-s>", function() vim.cmd("stopinsert"); do_confirm() end, km)
                    vim.keymap.set("i", "<CR>", function() vim.cmd("stopinsert"); do_confirm() end, km)
                    vim.keymap.set("i", "<S-CR>", function()
                      local pos = vim.api.nvim_win_get_cursor(win)
                      vim.api.nvim_buf_set_lines(buf, pos[1], pos[1], false, { "" })
                      vim.api.nvim_win_set_cursor(win, { pos[1] + 1, 0 })
                    end, km)
                    vim.keymap.set("i", "<C-j>", function()
                      local pos = vim.api.nvim_win_get_cursor(win)
                      vim.api.nvim_buf_set_lines(buf, pos[1], pos[1], false, { "" })
                      vim.api.nvim_win_set_cursor(win, { pos[1] + 1, 0 })
                    end, km)
                    vim.keymap.set("i", "<Tab>", function()
                      local row = vim.api.nvim_win_get_cursor(win)[1]
                      local text = (vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or "")
                      if text == "" or text:sub(1, 1) == "#" then return "<Tab>" end
                      local base_path = cwd .. "/" .. text
                      local dir = vim.fn.fnamemodify(base_path, ":h")
                      local partial = vim.fn.fnamemodify(base_path, ":t")
                      if vim.fn.isdirectory(dir) == 1 then
                        local matches = {}
                        for _, e in ipairs(vim.fn.readdir(dir)) do
                          if e:find(partial, 1, true) == 1 then
                            table.insert(matches, e)
                          end
                        end
                        if #matches == 1 then
                          local full = dir .. "/" .. matches[1]
                          local is_dir = vim.fn.isdirectory(full) == 1
                          local rel = matches[1] .. (is_dir and "/" or "")
                          local new_text = text .. rel:sub(#partial + 1)
                          vim.api.nvim_buf_set_lines(buf, row - 1, row, false, { new_text })
                          vim.api.nvim_win_set_cursor(win, { row, #new_text })
                        elseif #matches > 1 then
                          vim.notify("候选: " .. table.concat(matches, ", "))
                        end
                      end
                      return ""
                    end, { buffer = buf, silent = true, expr = true })
                    vim.keymap.set("i", "<C-n>", "<Tab>", { buffer = buf, silent = true, remap = true })
                    vim.keymap.set("i", "<C-p>", "<S-Tab>", { buffer = buf, silent = true, remap = true })

                    -- === Normal mode (preview) ===
                    vim.keymap.set("n", "<Esc>", do_cancel, km)
                    vim.keymap.set("n", "q", do_cancel, km)
                    vim.keymap.set("n", "i", function()
                      vim.cmd("startinsert")
                    end, km)
                    vim.keymap.set("n", "a", function()
                      vim.cmd("startinsert!")
                    end, km)
                    vim.keymap.set("n", "o", function()
                      local pos = vim.api.nvim_win_get_cursor(win)
                      vim.api.nvim_buf_set_lines(buf, pos[1], pos[1], false, { "" })
                      vim.api.nvim_win_set_cursor(win, { pos[1] + 1, 0 })
                      vim.cmd("startinsert")
                    end, km)
                    vim.keymap.set("n", "<C-s>", do_confirm, km)
                    vim.keymap.set("n", "<CR>", do_confirm, km)
                    vim.keymap.set("n", "<C-q>", do_cancel, km)
                    -- :q / :q! to close
                    vim.keymap.set("n", ":", function()
                      local input = vim.fn.input(":")
                      if input == "q" or input == "q!" or input == "quit" or input == "quit!" then
                        do_cancel()
                      end
                    end, km)
                    -- Ctrl+HJKL: navigate between windows
                    vim.keymap.set("n", "<C-h>", "<C-w>h", km)
                    vim.keymap.set("n", "<C-j>", "<C-w>j", km)
                    vim.keymap.set("n", "<C-k>", "<C-w>k", km)
                    vim.keymap.set("n", "<C-l>", "<C-w>l", km)
                    vim.api.nvim_create_autocmd("TextChangedI", {
                      buffer = buf,
                      callback = function() resize_win(win, buf) end,
                    })
                  end,
                },
              },
            },
          },
        },
      })
    end,
  },
}
