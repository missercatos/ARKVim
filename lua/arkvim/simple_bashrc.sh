# Minimal interactive bash for Neovim's <leader>ft terminal.
# Started as: bash --noprofile --rcfile <this file> -i
# No starship, no fastfetch, no user .bashrc; only a simple time + directory prompt.
#
# 能力（由 ble.sh 提供；未安装 ble.sh 时自动退化为普通 readline）：
#   - fish 风格自动补全：输入前缀后，灰色预览最可能的命令 / 路径 / 历史
#   - →（右方向键）、C-f、C-e、End 接受灰色的补全建议
#   - Tab 列出所有同前缀候选（再按 Tab 循环，继续输入可过滤）
#   - vi 模式：Esc 进入普通（预览）模式，i / a 回到插入模式

case $- in
  *i*) ;;
  *) return ;;
esac

# 清掉可能从外部环境继承来的花哨 prompt/命令
unset PROMPT_COMMAND
unset STARSHIP_SHELL

# [时间] 目录 $
PS1='\[\e[38;2;150;160;180m\][\t]\[\e[0m\] \[\e[38;2;115;218;202m\]\w\[\e[0m\] $ '
PS2='> '
PS0=''

# 基础交互设置（不加载用户的 .bashrc）
shopt -s histappend checkwinsize
HISTSIZE=5000
HISTFILESIZE=10000
HISTCONTROL=ignoreboth   # 不记录重复命令和以空格开头的命令

# ── 关键：Esc 立刻生效 ──
# readline 默认 keyseq-timeout=500ms，会把单个 Esc 当成转义序列的
# 开头而等半秒。vi 模式里这就是「按 Esc 要愣一下才进普通模式」的元凶。
if ((BASH_VERSINFO[0] > 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] >= 3))); then
  bind 'set keyseq-timeout 1' 2>/dev/null
fi
stty time 0 2>/dev/null   # 终端层也不要额外等待 Esc

# 只给 ls 上色，不改 prompt
alias ls='ls --color=auto'

# ── 可编程补全：git / ssh / systemctl / 包名等 ──
for _bc in /usr/share/bash-completion/bash_completion \
           /etc/bash_completion; do
  if [[ -r $_bc ]]; then
    source "$_bc"
    break
  fi
done
unset _bc

# ── ble.sh：fish 风格自动补全 + 语法高亮 + vi 模式 ──
# 安装：git clone --recursive https://github.com/akinomyoga/ble.sh
#       make -C ble.sh install PREFIX=~/.local
# 也可以用 $BLE_SH_DIR 指向其他位置（例如 Nix store）。
_ble_dir=
for _d in "${BLE_SH_DIR-}" \
          "${XDG_DATA_HOME:-$HOME/.local/share}/blesh" \
          "$HOME/.local/share/blesh" \
          /usr/share/blesh \
          /usr/local/share/blesh; do
  if [[ -n $_d && -r $_d/ble.sh ]]; then
    _ble_dir=$_d
    break
  fi
done
unset _d

if [[ $_ble_dir ]]; then
  source -- "$_ble_dir/ble.sh"

  # —— 自动补全（灰色内联建议）——
  # complete_auto_delay：停手 100ms 才计算建议。默认 1ms 等于每敲一个键
  # 都跑一遍补全（还会扫描 PATH），打字一快就发黏。100ms 后打字很轻，
  # 一停顿建议就出来。
  bleopt complete_auto_delay=100
  bleopt complete_auto_complete=1        # 显示灰色建议
  bleopt complete_menu_complete=1        # Tab = 菜单补全（列出候选并循环）
  bleopt complete_menu_filter=1          # 菜单打开时继续输入可过滤候选
  ble-face -s auto_complete fg=244       # 建议文字颜色：灰色

  # —— 性能：砍掉每键都要 stat/查类型的装饰性高亮 ——
  bleopt highlight_filename=             # 不再对路径做 stat 判定
  bleopt highlight_variable=             # 不再判断变量类型
  bleopt prompt_eol_mark=''              # 不画行尾的 [ble: EOF] 标记
  # 如果还想更快，把语法着色也关掉（会少一遍整行重绘）：
  # bleopt highlight_syntax=

  # —— vi 模式：Esc 普通模式，i / a 插入模式 ——
  bleopt default_keymap=vi

  # keymap_vi 是懒加载模块，相关选项要等它加载后再设置
  function arkvim/blesh-vimode {
    bind 'set keyseq-timeout 1' 2>/dev/null   # vi 模式下 Esc 也零延迟
    bleopt keymap_vi_mode_show=1         # 显示 -- INSERT -- / -- NORMAL -- 模式行
    bleopt keymap_vi_mode_name_insert=INSERT
    bleopt keymap_vi_mode_string_nmap=$'\e[1m-- NORMAL --\e[m'
    ble-bind -m vi_nmap --cursor 2       # 普通模式：方块光标
    ble-bind -m vi_imap --cursor 5       # 插入模式：竖线光标
  }
  blehook/eval-after-load keymap_vi arkvim/blesh-vimode
else
  # 没装 ble.sh：用最接近的原生 readline 行为兜底
  bind 'set show-all-if-ambiguous on'
  bind 'set menu-complete-display-prefix on'
fi
unset _ble_dir
