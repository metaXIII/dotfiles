# Keep PATH deduplicated automatically
typeset -U path PATH

# History settings
setopt histignorealldups sharehistory hist_ignore_space hist_reduce_blanks
HISTSIZE=10000
SAVEHIST=10000
HISTFILE=~/.zsh_history

# Use vi keybindings
bindkey -v
KEYTIMEOUT=1
bindkey '^R' history-incremental-search-backward

# Use modern completion system (cache compinit dump for 24h)
autoload -Uz compinit bashcompinit
_zcompdump=(${ZDOTDIR:-$HOME}/.zcompdump(N.mh-24))
if (( $#_zcompdump )); then
  compinit -C
else
  compinit
fi
unset _zcompdump
bashcompinit

zstyle ':completion:*' auto-description 'specify: %d'
zstyle ':completion:*' completer _expand _complete _correct _approximate
zstyle ':completion:*' format 'Completing %d'
zstyle ':completion:*' group-name ''
eval "$(dircolors -b)"
zstyle ':completion:*:default' list-colors ${(s.:.)LS_COLORS}
zstyle ':completion:*' list-prompt %SAt %p: Hit TAB for more, or the character to insert%s
zstyle ':completion:*' matcher-list '' 'm:{a-z}={A-Z}' 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=* l:|=*'
zstyle ':completion:*' menu select=long
zstyle ':completion:*' select-prompt %SScrolling active: current selection at %p%s
# zstyle ':completion:*' use-compctl false
zstyle ':completion:*' verbose true

zstyle ':completion:*:*:kill:*:processes' list-colors '=(#b) #([0-9]#)*=0=01;31'
zstyle ':completion:*:kill:*' command 'ps -u $USER -o pid,%cpu,tty,cputime,cmd'

source "$HOME/.config/zsh/env.cfg"

if command -v oh-my-posh >/dev/null 2>&1; then
  eval "$(oh-my-posh init zsh --config "$HOME/.config/zsh/zen.toml")"
fi
