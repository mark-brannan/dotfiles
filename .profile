# ~/.profile: the environment, for every login shell. POSIX sh only: sh and bash
# read it directly, zsh through .zprofile and .zshenv. Interactive settings go in
# .bashrc and .zshrc. Test: .local/bin/shell-profile.test.sh

# Take $1 out of PATH, however often it is there.
path_remove() {
    PATH=":$PATH:"
    while :; do
        case "$PATH" in
            *":$1:"*) PATH="${PATH%%":$1:"*}:${PATH#*":$1:"}" ;;
            *) break ;;
        esac
    done
    PATH="${PATH#:}"
    PATH="${PATH%:}"
}

# Move $1 to the front of PATH, if the directory exists.
path_prepend() {
    [ -d "$1" ] || return 0
    path_remove "$1"
    PATH="$1${PATH:+:$PATH}"
}

path_append() {
    [ -d "$1" ] || return 0
    path_remove "$1"
    PATH="${PATH:+$PATH:}$1"
}

# --- Package managers first, so that everything below outranks them. ---
# Homebrew: Apple Silicon and Intel install to different prefixes.
for brew in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    [ -x "$brew" ] && eval "$("$brew" shellenv sh)" && break
done
unset brew
# MacPorts goes last: it only fills in what macOS lacks.
path_append /opt/local/bin
path_append /opt/local/sbin

# --- npm: settings live here, not in ~/.npmrc. npm rewrites that file with an
# --- auth token on every login, so it is gitignored and holds credentials only.
export NPM_CONFIG_PACKAGE_LOCK=false
# nvm refuses to load while NPM_CONFIG_PREFIX is set: it manages a prefix per
# node version. So set ours only where nvm isn't in use: hosts running the OS's
# node, where global installs need a writable prefix of their own.
if [ -d "$HOME/.nvm" ]; then
    # Heal a shell spawned from one that set it before this guard existed.
    unset NPM_CONFIG_PREFIX
    export NVM_DIR="$HOME/.nvm"
    # In a function, so that nvm.sh does not read the shell's own arguments.
    load_nvm() { [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"; }
    load_nvm
    unset -f load_nvm
else
    export NPM_CONFIG_PREFIX="$HOME/.npm-global"
fi

# --- Lowest priority first: the last line wins. ---
path_prepend /Library/Frameworks/Python.framework/Versions/3.15/bin # python.org installer
# Not path_prepend: npm creates the directory on the first global install.
[ -d "$HOME/.nvm" ] || { path_remove "$HOME/.npm-global/bin"; PATH="$HOME/.npm-global/bin${PATH:+:$PATH}"; }
path_prepend "$HOME/.elan/bin" # Lean's toolchain manager
path_prepend "$HOME/bin"
path_prepend "$HOME/.local/bin"
# The Claude Code tools. Last, so that its gh wrapper comes before any other gh.
path_prepend "$HOME/.claude/bin"
export PATH
unset -f path_remove path_prepend path_append

export GITHUB_USERNAME=mark-brannan
export CLAUDE_CODE_TMPDIR="$HOME/.local/state/claude-tmpdir"
# sops on macOS looks in ~/Library/Application Support, not ~/.config, so a bare
# `sops -d` fails to find the age identity that bootstrap installs here.
if [ -f "$HOME/.config/sops/age/keys.txt" ]; then
    export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"
fi

export PROFILE_LOADED=1 # .zshenv reads it

if [ -n "${BASH_VERSION:-}" ] && [ -f "$HOME/.bashrc" ]; then
    . "$HOME/.bashrc"
fi
