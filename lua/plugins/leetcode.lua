-- LeetCode 刷题：https://github.com/kawre/leetcode.nvim
-- 打开方式：:Leet（终端里也可以用 nvim leetcode.nvim 直接进入独立模式）
local leet_arg = "leetcode.nvim"

return {
  {
    "kawre/leetcode.nvim",
    lazy = leet_arg ~= vim.fn.argv(0, -1),
    cmd = "Leet",
    -- 题面格式化用的 html tree-sitter parser 已由 LazyVim 的 ensure_installed 安装，
    -- 这里不再写 build = ":TSUpdate html"（懒加载时 nvim-treesitter 未加载，会报 TSUpdate 不存在）
    dependencies = {
      "nvim-lua/plenary.nvim",
      "MunifTanjim/nui.nvim",
    },
    opts = {
      arg = leet_arg,
      -- 默认语言，进题后可用 :Leet lang 切换
      lang = "cpp",
      cn = {
        enabled = true, -- 使用国内站 leetcode.cn
        translator = true,
        translate_problems = true,
      },
      plugins = {
        -- 允许在已有文件的 Neovim 会话里直接 :Leet，不必先清空已列出的 buffer
        non_standalone = true,
      },
      picker = { provider = "snacks-picker" },
      editor = {
        -- 保留已保存的代码，下次进入题目继续使用（可用 :Leet reset 重置为模板）
        reset_previous_code = false,
        fold_imports = true,
      },
      description = {
        position = "left",
        width = "40%",
        show_stats = true,
      },
      console = {
        open_on_runcode = true,
        dir = "row",
        size = { width = "90%", height = "75%" },
        result = { size = "60%" },
        testcase = { virt_text = true, size = "40%" },
      },
      keys = {
        toggle = { "q" },
        confirm = { "<CR>" },
        reset_testcases = "r",
        use_testcase = "U",
        focus_testcases = "H",
        focus_result = "L",
      },
    },
    config = function(_, opts)
      local cookie = require("arkvim.leetcode_cookie")
      local extra = require("arkvim.leetcode_extra")
      extra.setup()
      require("arkvim.leetcode_logo").install()
      opts.hooks = opts.hooks or {}
      opts.hooks.enter = opts.hooks.enter or {}
      table.insert(opts.hooks.enter, function()
        extra.patch_stats_menu()
      end)
      opts.hooks.question_enter = opts.hooks.question_enter or {}
      table.insert(opts.hooks.question_enter, function(q)
        extra.on_question(q)
      end)
      opts.hooks.leave = opts.hooks.leave or {}
      table.insert(opts.hooks.leave, function()
        extra.on_leave()
      end)

      local function browser_label(name)
        if name == "firefox" then
          return "Firefox"
        end
        if name then
          return "Chromium/" .. name
        end
        return "浏览器"
      end

      local function sync_cookie()
        local res = cookie.sync()
        if res.status == "ok" then
          if res.changed then
            vim.notify(
              ("LeetCode: 已从 %s 同步 Cookie（账号: %s）"):format(
                browser_label(res.browser),
                res.username ~= "" and res.username or "当前账号"
              ),
              vim.log.levels.INFO,
              { title = "leetcode.nvim" }
            )
          end
        else
          vim.notify(res.message or "同步 LeetCode Cookie 失败", vim.log.levels.WARN, { title = "leetcode.nvim" })
        end
      end

      local leetcode = require("leetcode")
      local cmd = require("leetcode.command")

      -- 统计页日历使用当前主题色板渐变色
      opts.theme = vim.tbl_deep_extend("force", opts.theme or {}, extra.calendar_theme())

      -- 先 setup：non_standalone 插件会在这里覆盖 leetcode.start，必须等它覆盖完再包装
      leetcode.setup(opts)

      -- 只包装一次，避免重载/重复 setup 时套娃
      if not leetcode._arkvim_cookie_wrapped then
        leetcode._arkvim_cookie_wrapped = true

        -- 从 arkvim 启动页（Snacks dashboard）按 :Leet 时，启动页是未列出的 buffer，
        -- 插件会误判为独立模式：在同一窗口 enew 覆盖启动页，导致 :q 直接退出 nvim。
        -- 这里强制走 non_standalone 流程，在新 tab 打开 Leet、保留启动页，
        -- 退出 Leet 关闭该 tab 后自然回到 arkvim 主页面；只有主页面上的 :q/:qall 才退出 nvim。
        local function is_home_page()
          local buf = vim.api.nvim_get_current_buf()
          local ft = vim.bo[buf].filetype
          return ft == "snacks_dashboard" or vim.b[buf].snacks_main == true
        end

        -- 首次启动 / 独立模式 / :Leet exit 后再次进入都会走这里
        local orig_start = leetcode.start
        leetcode.start = function(on_vimenter)
          sync_cookie()
          if on_vimenter or not is_home_page() then
            return orig_start(on_vimenter)
          end

          local orig_should_skip = leetcode.should_skip
          leetcode.should_skip = function()
            leetcode.should_skip = orig_should_skip
            return false, false
          end
          local ok, res = pcall(orig_start, on_vimenter)
          leetcode.should_skip = orig_should_skip
          if not ok then
            error(res)
          end
          return res
        end

        -- 插件启动后 :Leet 命令由 cmd.exec 接管；无参数或 :Leet menu 时也刷新 Cookie
        local orig_exec = cmd.exec
        cmd.exec = function(args)
          local a = args and args.args or ""
          if a == "" or a:match("^%s*menu%s*$") then
            sync_cookie()
          end
          return orig_exec(args)
        end
      end
    end,
  },
}
