-- 过滤未安装的 formatter/linter 警告：等对应插件真正加载后再执行，不提前 require 它们。
local function on_plugin_load(name, fn)
  vim.api.nvim_create_autocmd("User", {
    pattern = "LazyLoad",
    callback = function(ev)
      if ev.data == name then
        fn()
      end
    end,
  })
end

return {
  {
    "mfussenegger/nvim-lint",
    optional = true,
    init = function()
      on_plugin_load("nvim-lint", function()
        require("arkvim.lint").filter_missing()
      end)
    end,
  },
  {
    "stevearc/conform.nvim",
    optional = true,
    init = function()
      on_plugin_load("conform.nvim", function()
        require("arkvim.format").filter_missing()
      end)
    end,
  },
}
