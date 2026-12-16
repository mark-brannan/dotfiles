# ~/.profile: executed by the command interpreter for login shells.
# This file is not read by bash(1), if ~/.bash_profile or ~/.bash_login
# exists.
# see /usr/share/doc/bash/examples/startup-files for examples.
# the files are located in the bash-doc package.

# the default umask is set in /etc/profile; for setting the umask
# for ssh logins, install and configure the libpam-umask package.
#umask 022

# if running bash
if [ -n "$BASH_VERSION" ]; then
    # include .bashrc if it exists
    if [ -f "$HOME/.bashrc" ]; then
	. "$HOME/.bashrc"
    fi
fi

# set PATH so it includes user's private bin if it exists
if [ -d "$HOME/bin" ] ; then
    PATH="$HOME/bin:$PATH"
fi

# set PATH so it includes user's private bin if it exists
if [ -d "$HOME/.local/bin" ] ; then
    PATH="$HOME/.local/bin:$PATH"
fi

# the Claude Code tools, from the mark-brannan/claude clone at ~/.claude
if [ -d "$HOME/.claude/bin" ] ; then
    PATH="$HOME/.claude/bin:$PATH"
fi

set -o vi

# --- npm: settings live here, not in ~/.npmrc. npm rewrites that file with an
# --- auth token on every login, so it is gitignored and holds credentials only.
# --- Mirrored in ~/.zshenv, which zsh reads instead of this file. ---
export NPM_CONFIG_PACKAGE_LOCK=false
# nvm refuses to load while NPM_CONFIG_PREFIX is set — it manages a prefix per
# node version. So set ours only where nvm isn't in use: hosts running the OS's
# node, where global installs need a writable prefix of their own. The PATH
# entry is unguarded because npm creates the directory on first global install.
if [ ! -d "$HOME/.nvm" ]; then
    export NPM_CONFIG_PREFIX="$HOME/.npm-global"
    PATH="$NPM_CONFIG_PREFIX/bin:$PATH"
else
    # Heal a shell spawned from one that set it before this guard existed.
    unset NPM_CONFIG_PREFIX
fi

# --- Mac-only, from the old chezmoi config. Guarded so it's inert everywhere else. ---
if [ "$(uname -s)" = "Darwin" ]; then
    if [ -x /opt/homebrew/bin/brew ]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [ -x /usr/local/bin/brew ]; then
        eval "$(/usr/local/bin/brew shellenv)"
    fi

    export NVM_DIR="$HOME/.nvm"
    [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm
    [ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion
fi

# sops looks in ~/Library/Application Support/sops/age on macOS, where the key is not.
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"
