-- oil.nvim: edit the filesystem like a normal buffer (vim-vinegar style)
-- Tree explorer (<space>e) stays as Snacks explorer; oil is a fast overlay/manager.
local start_in_dir = vim.fn.argc(-1) > 0 and vim.fn.isdirectory(vim.fn.argv(0)) == 1

return {
  {
    "stevearc/oil.nvim",
    -- 普通启动不加载；只有启动参数本身就是目录时才随启动加载
    lazy = not start_in_dir,
    cmd = { "Oil" },
    init = function()
      -- 普通启动/编辑文件时不加载 oil；只有真正打开目录时才加载
      vim.api.nvim_create_autocmd("BufEnter", {
        callback = function(args)
          local name = vim.api.nvim_buf_get_name(args.buf)
          if name ~= "" and vim.fn.isdirectory(name) == 1 then
            require("lazy").load({ plugins = { "oil.nvim" } })
            vim.schedule(function()
              if vim.api.nvim_buf_is_valid(args.buf) then
                vim.api.nvim_buf_call(args.buf, function()
                  pcall(vim.cmd, "edit")
                end)
              end
            end)
          end
        end,
      })
    end,
    keys = {
      {
        "<leader>o",
        function()
          require("oil").toggle_float(vim.fn.expand("%:p:h"))
        end,
        desc = "Oil: parent directory",
      },
      {
        "<leader>O",
        function()
          require("oil").toggle_float()
        end,
        desc = "Oil: cwd",
      },
      {
        "-",
        "<CMD>Oil<CR>",
        desc = "Oil: open parent directory",
      },
    },
    opts = {
      -- oil takes over directory buffers (`nvim .`, `:e dir`)
      default_file_explorer = true,
      columns = { "icon" },
      buf_options = {
        buflisted = false,
        bufhidden = "hide",
      },
      win_options = {
        wrap = false,
        signcolumn = "no",
        cursorcolumn = false,
        foldcolumn = "0",
        spell = false,
        list = false,
        conceallevel = 3,
        concealcursor = "nvic",
      },
      delete_to_trash = false,
      skip_confirm_for_simple_edits = false,
      prompt_save_on_select_new_entry = true,
      cleanup_delay_ms = 2000,
      lsp_file_methods = {
        enabled = true,
        timeout_ms = 1000,
        autosave_changes = false,
      },
      constrain_cursor = "editable",
      watch_for_changes = false,
      use_default_keymaps = true,
      view_options = {
        show_hidden = false,
        natural_order = "fast",
        case_insensitive = false,
        sort = {
          { "type", "asc" },
          { "name", "asc" },
        },
      },
      float = {
        padding = 2,
        max_width = 0,
        max_height = 0,
        border = "rounded",
        win_options = { winblend = 0 },
      },
    },
  },
}
