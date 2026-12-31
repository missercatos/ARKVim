-- AI 集成：agent-buffer.nvim（任意 CLI Agent 作为普通终端 Buffer）
-- 旧 sidekick.nvim 已移除，避免快捷键冲突。
return {
  {
    "dusk1644/agent-buffer.nvim",
    cmd = {
      "AgentBuffer",
      "AgentBufferNew",
      "AgentBufferSend",
      "AgentBufferTell",
      "AgentBufferRestart",
      "AgentBufferKill",
    },
    keys = {
      { "<leader>Aa", "<Plug>(AgentBufferOpen)", remap = true, desc = "Agent: 打开/跳转" },
      { "<leader>Ao", "<Plug>(AgentBufferOpen)", remap = true, desc = "Agent: 打开/跳转" },
      { "<leader>An", function() require("agent-buffer").new() end, desc = "Agent: 新建会话" },
      { "<leader>Al", "<Plug>(AgentBufferSendLine)", remap = true, desc = "Agent: 发送当前行" },
      { "<leader>AL", "<Plug>(AgentBufferSendLineAndSubmit)", remap = true, desc = "Agent: 发送当前行并提交" },
      {
        "<leader>Av",
        "<Plug>(AgentBufferSendVisual)",
        mode = "x",
        remap = true,
        desc = "Agent: 发送选中内容",
      },
      {
        "<leader>AV",
        "<Plug>(AgentBufferSendVisualAndSubmit)",
        mode = "x",
        remap = true,
        desc = "Agent: 发送选中内容并提交",
      },
      {
        "<leader>Ac",
        function() require("agent-buffer").open_current_file() end,
        desc = "Agent: 打开当前文件并发送路径",
      },
      { "<leader>Ar", function() require("agent-buffer").restart() end, desc = "Agent: 重启" },
      { "<leader>Ak", function() require("agent-buffer").kill() end, desc = "Agent: 终止" },
    },
    opts = {
      default_profile = "claude",
      auto_insert = true,
      close_on_exit = true,
      notify_on_exit = "hidden",
      normal_scroll = true,
    },
    config = function(_, opts)
      require("agent-buffer").setup(opts)
    end,
  },
}
