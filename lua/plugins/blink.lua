-- 补全细节增强（blink.cmp）
-- 目标：菜单里能看到函数签名/来源、自动文档、签名帮助、幽灵文本；
-- 同时保持 LSP 为首选来源，避免补全列表被 buffer 词淹没。

-- 补全菜单的 j/k 导航模式状态：
-- 菜单打开时按 Tab 激活，之后 j/k 上下选择；未激活时 j/k 正常输入字母。
local nav = { active = false, buf = nil, row = nil, col = nil }
-- 命令行补全导航模式：Tab 激活后 j/k 上下选择，Enter 接受并执行
local cmd_nav = false
local function cmdnav_activate()
  cmd_nav = true
end
local function cmdnav_reset()
  cmd_nav = false
end
local function nav_activate()
  local cur = vim.api.nvim_win_get_cursor(0)
  nav.active = true
  nav.buf = vim.api.nvim_get_current_buf()
  nav.row = cur[1]
  nav.col = cur[2]
end
local function nav_valid(cmp)
  if not nav.active or not cmp.is_menu_visible() then
    return false
  end
  local cur = vim.api.nvim_win_get_cursor(0)
  return vim.api.nvim_get_current_buf() == nav.buf and cur[1] == nav.row and cur[2] == nav.col
end
local function nav_reset()
  nav.active = false
end

return {
  {
    "saghen/blink.cmp",
    optional = true,
    init = function()
      -- 预加载补全引擎：避免第一次进入 insert 后才开始加载，
      -- 导致刚输入几个字符时补全菜单还没就绪。
      vim.api.nvim_create_autocmd("User", {
        pattern = "VeryLazy",
        once = true,
        callback = function()
          pcall(function()
            require("lazy").load({ plugins = { "blink.cmp" } })
          end)
        end,
      })
      -- 离开插入模式 / 输入内容 / 菜单关闭时退出 j/k 导航模式
      local grp = vim.api.nvim_create_augroup("arkvim_blink_nav", { clear = true })
      vim.api.nvim_create_autocmd({ "TextChangedI", "CursorMovedI", "InsertLeave" }, {
        group = grp,
        callback = nav_reset,
      })
      vim.api.nvim_create_autocmd("User", {
        group = grp,
        pattern = "BlinkCmpHide",
        callback = nav_reset,
      })
      -- 命令行补全：离开/修改 cmdline（且不是选择动作）时退出导航模式
      vim.api.nvim_create_autocmd({ "CmdlineEnter", "CmdlineLeave" }, {
        group = grp,
        callback = cmdnav_reset,
      })
      vim.api.nvim_create_autocmd("CmdlineChanged", {
        group = grp,
        callback = function()
          if not cmd_nav then
            return
          end
          -- 只有用户真正改动文本（不是 select_next/select_prev）才重置；
          -- select 动作在 auto_insert=false 下不会改文本，因此这里可安全重置。
          cmdnav_reset()
        end,
      })
    end,
    opts = {
      keymap = {
        -- 补全菜单打开时按 Tab 进入候选导航，再用 j/k 上下选择；Enter 接受。
        -- 未进入导航模式时 j/k 仍然正常输入字母。
        ["<Tab>"] = {
          function(cmp)
            if cmp.is_menu_visible() then
              nav_activate()
              return true
            end
            return false
          end,
          "snippet_forward",
          "fallback",
        },
        ["<S-Tab>"] = { "snippet_backward", "fallback" },
        ["j"] = {
          function(cmp)
            if not nav_valid(cmp) then
              return false
            end
            return cmp.select_next()
          end,
          "fallback",
        },
        ["k"] = {
          function(cmp)
            if not nav_valid(cmp) then
              return false
            end
            return cmp.select_prev()
          end,
          "fallback",
        },
        -- 保持 blink 原生的接受逻辑（菜单或 ghost text 可见时都能接受）
        ["<CR>"] = { "select_and_accept", "fallback" },
      },
      cmdline = {
        enabled = true,
        keymap = {
          preset = "cmdline",
          ["<Right>"] = false,
          ["<Left>"] = false,
          -- Tab 进入导航模式，不自动向下/接受；之后 j/k 上下选择，Enter 接受并执行
          ["<Tab>"] = {
            function(cmp)
              cmdnav_activate()
              if not cmp.is_menu_visible() then
                pcall(function()
                  cmp.show()
                end)
              end
              if cmp.is_menu_visible() then
                return cmp.select_next()
              end
              return true
            end,
            "fallback",
          },
          ["<S-Tab>"] = {
            function(cmp)
              if cmp.is_menu_visible() then
                cmdnav_activate()
                return cmp.select_prev()
              end
              return false
            end,
            "fallback",
          },
          ["j"] = {
            function(cmp)
              if cmd_nav and cmp.is_menu_visible() then
                return cmp.select_next()
              end
              return false
            end,
            "fallback",
          },
          ["k"] = {
            function(cmp)
              if cmd_nav and cmp.is_menu_visible() then
                return cmp.select_prev()
              end
              return false
            end,
            "fallback",
          },
          ["<CR>"] = {
            function(cmp)
              -- 没有按 Tab 进入补全选择时，回车直接执行原样输入的命令（例如 :q 就只是 :q）
              if cmd_nav and cmp.is_menu_visible() then
                return cmp.select_accept_and_enter()
              end
              return false
            end,
            "fallback",
          },
        },
        completion = {
          list = { selection = { preselect = false, auto_insert = false } },
          menu = {
            auto_show = function(ctx)
              return vim.fn.getcmdtype() == ":"
            end,
          },
          ghost_text = { enabled = true },
        },
      },
      sources = {
        providers = {
          lsp = {
            -- LSP 候选优先于 snippets/buffer，避免 \bin 被同分的 snippet
            -- （如 \problemindex）抢到预选第一位，导致回车接受错候选。
            score_offset = 10,
            -- clangd 会在 label 前加 include 指示符（" " 或 "•"），
            -- 菜单里显示成 " NEWOEDER" 很怪，这里去掉；filterText 仍然正确。
            transform_items = function(ctx, items)
              for _, item in ipairs(items) do
                if item.client_name == "clangd" and type(item.label) == "string" then
                  item.label = item.label:gsub("^[ •]", "")
                end
              end
              local ft = ctx.bufnr and vim.bo[ctx.bufnr].filetype or ""
              if ft == "tex" or ft == "plaintex" then
                local ok, latex_completion = pcall(require, "arkvim.latex_completion")
                if ok then
                  items = latex_completion.augment(ctx, items)
                end
              end
              return items
            end,
          },
        },
      },
      completion = {
        -- 补全项详情：自动显示文档（函数/类型说明）
        documentation = {
          auto_show = true,
          auto_show_delay_ms = 200,
          update_delay_ms = 50,
          treesitter_highlighting = true,
          window = { border = "rounded", max_height = 20 },
        },
        -- 菜单：kind 图标 | 名称 + 签名 | 来源
        menu = {
          border = "rounded",
          draw = {
            treesitter = { "lsp", "buffer" },
            columns = {
              { "kind_icon" },
              { "label", "label_description", gap = 1 },
              { "source_name" },
            },
          },
        },
        -- 幽灵文本：选中项直接预览
        ghost_text = {
          enabled = true,
          show_with_selection = true,
          show_without_selection = true,
          show_with_menu = true,
          show_without_menu = true,
        },
        list = {
          max_items = 200,
          selection = { preselect = true, auto_insert = false },
        },
        -- 退格/关键字/触发字符时都重新弹补全；不在进入插入模式时强行弹出
        trigger = {
          show_on_backspace = true,
          show_on_backspace_in_keyword = true,
          show_on_keyword = true,
          show_on_trigger_character = true,
          show_on_insert = false,
        },
        accept = {
          resolve_timeout_ms = 500,
        },
      },
      -- 函数参数签名帮助
      signature = {
        enabled = true,
        trigger = {
          enabled = true,
          show_on_keyword = true,
          show_on_trigger_character = true,
        },
        window = {
          border = "rounded",
          show_documentation = true,
        },
      },
    },
  },
}
