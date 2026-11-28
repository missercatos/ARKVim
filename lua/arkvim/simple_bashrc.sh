# Minimal interactive bash for Neovim's <leader>ft terminal.
# Started as: bash --noprofile --rcfile <this file> -i
# No starship, no fastfetch, no user .bashrc; only a simple time + directory prompt.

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

# 只给 ls 上色，不改 prompt
alias ls='ls --color=auto'
