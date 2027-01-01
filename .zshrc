# See https://scottspence.com/posts/speeding-up-my-zsh-shell
DISABLE_AUTO_UPDATE="true"
DISABLE_MAGIC_FUNCTIONS="true"
DISABLE_COMPFIX="true"

# Cache completions aggressively.
# stat's mtime flags aren't portable (BSD/macOS vs GNU/Linux), so branch on OS
# to get the zcompdump's day-of-year either way.
fpath=(${HOMEBREW_PREFIX:-/nonexistent}/share/zsh/site-functions(N) $fpath)
autoload -Uz compinit
if [[ "$OSTYPE" == darwin* ]]; then
    _zcompdump_day=$(stat -f '%Sm' -t '%j' ~/.zcompdump 2>/dev/null)
else
    _zcompdump_day=$(date -d "@$(stat -c '%Y' ~/.zcompdump 2>/dev/null)" +'%j' 2>/dev/null)
fi
if [ "$(date +'%j')" != "$_zcompdump_day" ]; then
    compinit
else
    compinit -C
fi
unset _zcompdump_day
_comp_options+=(globdots)

# 1password cli
# -eval "$(op completion zsh)"; compdef _op op

# Path to your Oh My Zsh installation.
export ZSH="$HOME/.oh-my-zsh"

# See https://github.com/ohmyzsh/ohmyzsh/wiki/Themes
ZSH_THEME="spaceship"

# Uncomment the following line to use hyphen-insensitive completion.
# Case-sensitive completion must be off. _ and - will be interchangeable.
HYPHEN_INSENSITIVE="true"

# Uncomment one of the following lines to change the auto-update behavior
# zstyle ':omz:update' mode disabled  # disable automatic updates
# zstyle ':omz:update' mode auto      # update automatically without asking
# zstyle ':omz:update' mode reminder  # just remind me to update when it's time

# Uncomment the following line to change how often to auto-update (in days).
# zstyle ':omz:update' frequency 13

# Uncomment the following line if pasting URLs and other text is messed up.
# DISABLE_MAGIC_FUNCTIONS="true"

# Uncomment the following line to disable colors in ls.
# DISABLE_LS_COLORS="true"

# Uncomment the following line to disable auto-setting terminal title.
# DISABLE_AUTO_TITLE="true"

# Uncomment the following line to enable command auto-correction.
# ENABLE_CORRECTION="true"

# Autosuggest settings
ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE="fg=#663399,standout"
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE="20"
ZSH_AUTOSUGGEST_USE_ASYNC=1

# Uncomment the following line to display red dots whilst waiting for completion.
# You can also set it to another string to have that shown instead of the default red dots.
# e.g. COMPLETION_WAITING_DOTS="%F{yellow}waiting...%f"
# Caution: this setting can cause issues with multiline prompts in zsh < 5.7.1 (see #5765)
# COMPLETION_WAITING_DOTS="true"

# Uncomment the following line if you want to disable marking untracked files
# under VCS as dirty. This makes repository status check for large repositories
# much, much faster.
DISABLE_UNTRACKED_FILES_DIRTY="true"

# Uncomment the following line if you want to change the command execution time
# stamp shown in the history command output.
# You can set one of the optional three formats:
# "mm/dd/yyyy"|"dd.mm.yyyy"|"yyyy-mm-dd"
# or set a custom format using the strftime function format specifications,
# see 'man strftime' for details.
# HIST_STAMPS="mm/dd/yyyy"

# Would you like to use another custom folder than $ZSH/custom?
# ZSH_CUSTOM=/path/to/new-custom-folder

# Carefully ordered plugins (syntax highlighting must be last)
plugins=(
  git
  zsh-vi-mode
  spaceship-vi-mode
  zsh-autosuggestions
  zsh-syntax-highlighting
)

# Guarded: a fresh machine may not have oh-my-zsh installed yet, and this
# shouldn't break login if so.
if [ -f "$ZSH/oh-my-zsh.sh" ]; then
    source "$ZSH/oh-my-zsh.sh"
else
    # Not the ohmyz.sh installer: it replaces this file.
    echo "oh-my-zsh not found at $ZSH; run ~/.local/bin/dotfiles-zsh-setup.sh"
fi

# User configuration

# export MANPATH="/usr/local/man:$MANPATH"

# You may need to manually set your language environment
# export LANG=en_US.UTF-8

# Alias expansion function
globalias() {
   if [[ $LBUFFER =~ '[a-zA-Z0-9]+$' ]]; then
       zle _expand_alias
       zle expand-word
   fi
   zle self-insert
}
zle -N globalias
bindkey " " globalias
bindkey "^[[Z" magic-space
bindkey -M isearch " " magic-space

# Lazy load SSH agent
function _load_ssh_agent() {
    if [ -z "$SSH_AUTH_SOCK" ]; then
        eval "$(ssh-agent -s)" > /dev/null
        ssh-add ~/.ssh/id_github_sign_and_auth 2>/dev/null
    fi
}
autoload -U add-zsh-hook
add-zsh-hook precmd _load_ssh_agent

# Fall back rather than name an editor that may not be installed: EDITOR
# pointing at a missing binary breaks git, crontab and anything else that
# shells out to it.
if [[ -n $SSH_CONNECTION ]]; then
  export EDITOR='vim'
elif (( $+commands[nvim] )); then
  export EDITOR='nvim'
elif (( $+commands[vim] )); then
  export EDITOR='vim'
else
  export EDITOR='vi'
fi
set -o vi
# Always starting with insert mode for each command line
ZVM_LINE_INIT_MODE=$ZVM_MODE_INSERT

setopt AUTO_PUSHD        # Push the current directory visited on the stack.
setopt PUSHD_IGNORE_DUPS # Do not store duplicates in the stack.

# Compilation flags
# export ARCHFLAGS="-arch $(uname -m)"

# Set personal aliases, overriding those provided by Oh My Zsh libs,
# plugins, and themes. Aliases can be placed here, though Oh My Zsh
# users are encouraged to define aliases within a top-level file in
# the $ZSH_CUSTOM folder, with .zsh extension. Examples:
# - $ZSH_CUSTOM/aliases.zsh
# - $ZSH_CUSTOM/macos.zsh
# For a full list of active aliases, run `alias`.
#
# Example aliases
# alias zshconfig="mate ~/.zshrc"
# alias ohmyzsh="mate ~/.oh-my-zsh"

export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion

# Source aliases last
[ -f ~/.zsh_aliases ] && source ~/.zsh_aliases

# Secrets decrypted by `yadm bootstrap` (sops+age) land here, never in git.
# See secrets/*.sops.env and .config/yadm/bootstrap. claude-token.env and
# github-token.env are excluded from this loop on purpose — see the `claude`
# wrapper below, which scopes CLAUDE_CODE_OAUTH_TOKEN and
# GITHUB_PERSONAL_ACCESS_TOKEN to just that command instead of exporting them
# into every shell and everything the shell spawns. agent-bot.env holds the
# agent GitHub App's private key; only bin/gh-agent in the Claude layer reads
# it, and no shell should carry it.
for _secret_file in "$HOME"/.config/secrets/*.env(N); do
  case "$_secret_file" in
    */claude-token.env|*/github-token.env|*/agent-bot.env) continue ;;
  esac
  [ -r "$_secret_file" ] && source "$_secret_file"
done
unset _secret_file

# CLAUDE_CODE_OAUTH_TOKEN and GITHUB_PERSONAL_ACCESS_TOKEN stay out of the
# general environment (see the excluded loop above) and are exported only
# for the duration of this one command, in a subshell, so they never leak
# into the interactive shell. GITHUB_PERSONAL_ACCESS_TOKEN shares this
# wrapper because it's only ever needed by the GitHub MCP server that
# `claude` itself launches.
claude() {
  local _tok="$HOME/.config/secrets/claude-token.env"
  local _gh_tok="$HOME/.config/secrets/github-token.env"
  (
    # The long-lived token overrides a saved login, and Remote Control refuses
    # it: load it only where no login is saved. A Mac keeps its login in the
    # Keychain, which is locked over SSH, so there the token still loads.
    grep -qs claudeAiOauth "$HOME/.claude/.credentials.json" ||
      { [[ "$OSTYPE" == darwin* && -z "${SSH_CONNECTION:-}" ]] &&
        security find-generic-password -s 'Claude Code-credentials' -w 2>/dev/null |
          grep -q claudeAiOauth; } ||
      { [ -r "$_tok" ] && source "$_tok"; }
    # github-token.env follows dotfiles-add-secret.sh's plain KEY=value
    # convention (no `export`), so export it here for the MCP server
    # subprocess to inherit it.
    [ -r "$_gh_tok" ] && source "$_gh_tok" && export GITHUB_PERSONAL_ACCESS_TOKEN
    command claude "$@"
  )
}


test -e "${HOME}/.iterm2_shell_integration.zsh" && source "${HOME}/.iterm2_shell_integration.zsh"

