
# npm: settings live here, not in ~/.npmrc. npm rewrites that file with an auth
# token on every login, so it is gitignored and holds credentials only.
# Mirrored in ~/.profile, which zsh does not read.
export NPM_CONFIG_PACKAGE_LOCK=false
# nvm refuses to load while NPM_CONFIG_PREFIX is set — it manages a prefix per
# node version. So set ours only where nvm isn't in use: hosts running the OS's
# node, where global installs need a writable prefix of their own. The PATH
# entry is unguarded because npm creates the directory on first global install.
if [ ! -d "$HOME/.nvm" ]; then
    export NPM_CONFIG_PREFIX="$HOME/.npm-global"
    export PATH="$NPM_CONFIG_PREFIX/bin:$PATH"
else
    # Heal a shell spawned from one that set it before this guard existed.
    unset NPM_CONFIG_PREFIX
fi

export GITHUB_USERNAME=mark-brannan

# sops looks in ~/Library/Application Support/sops/age on macOS, where the key is not.
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"

# MacPorts (sops, age): non-interactive shells, such as ssh host 'cmd', read only this file.
for d in /opt/local/bin /opt/local/sbin; do
    [ -d "$d" ] && case ":$PATH:" in *":$d:"*) ;; *) PATH="$PATH:$d" ;; esac
done
export PATH
