#!/bin/sh
# dotfiles-zsh-setup.sh — install what .zshrc loads: oh-my-zsh, the spaceship
# theme, and the plugins its `plugins=(...)` names that oh-my-zsh doesn't ship.
# POSIX sh. Idempotent: an existing clone is left as it is.
#
# Plain git clones over https, so no ssh key is needed. Never the oh-my-zsh
# installer: it replaces ~/.zshrc, which is tracked here.
#
# Usage: dotfiles-zsh-setup.sh [--check | --dry-run]
#   --check    change nothing; name each missing piece, exit 1 if any is
#   --dry-run  print the clones it would make, change nothing
# Exit 0 when everything is in place afterwards, 1 when something is not.
# Env: ZSH and ZSH_CUSTOM as oh-my-zsh reads them; DOTFILES_ZSH_GIT_BASE
# (default https://github.com) for the tests.
set -u

MODE=install
case "${1:-}" in
  '') ;;
  --check) MODE=check ;;
  --dry-run) MODE=dry-run ;;
  *) echo "usage: dotfiles-zsh-setup.sh [--check | --dry-run]" >&2; exit 2 ;;
esac

ZSH_DIR="${ZSH:-$HOME/.oh-my-zsh}"
CUSTOM="${ZSH_CUSTOM:-$ZSH_DIR/custom}"
BASE="${DOTFILES_ZSH_GIT_BASE:-https://github.com}"
missing=0

# want <dir> <file inside it that proves the clone is usable> <owner/repo>
want() {
  dir=$1; file=$2; repo=$3
  [ -f "$dir/$file" ] && return 0
  case "$MODE" in
    check)
      echo "missing: $dir/$file (from $repo)"
      missing=$((missing + 1)); return 1 ;;
    dry-run)
      echo "would clone $BASE/$repo -> $dir"; return 0 ;;
  esac
  # A directory that exists without the file is someone else's: say so,
  # don't clone over it or delete it.
  if [ -e "$dir" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ]; then
    echo "    $dir exists but has no $file; left alone. Move it aside and re-run." >&2
    missing=$((missing + 1)); return 1
  fi
  mkdir -p "$(dirname "$dir")"
  if git clone -q --depth 1 "$BASE/$repo.git" "$dir" && [ -f "$dir/$file" ]; then
    echo "    cloned $repo -> $dir"
  else
    echo "    FAILED to clone $repo -> $dir" >&2
    missing=$((missing + 1)); return 1
  fi
}

if [ "$MODE" = install ] && ! command -v git >/dev/null 2>&1; then
  echo "git missing; install it, then re-run $0" >&2
  exit 1
fi

# oh-my-zsh first: the custom/ directory the rest go into is inside it, and
# cloning them without it would leave $ZSH non-empty and block its clone.
if ! want "$ZSH_DIR" oh-my-zsh.sh ohmyzsh/ohmyzsh && [ "$MODE" = install ]; then
  exit 1
fi

# Present already if oh-my-zsh would find it: it looks for a theme in
# $ZSH_CUSTOM, $ZSH_CUSTOM/themes and $ZSH/themes, and a plugin in
# $ZSH_CUSTOM/plugins and $ZSH/plugins. A machine set up by hand may have
# either anywhere it looks; cloning a second copy would only confuse it.
found_theme() {
  for t in "$CUSTOM/$1.zsh-theme" "$CUSTOM/themes/$1.zsh-theme" "$ZSH_DIR/themes/$1.zsh-theme"; do
    [ -f "$t" ] && return 0
  done
  return 1
}
found_plugin() {
  [ -f "$CUSTOM/plugins/$1/$1.plugin.zsh" ] || [ -f "$ZSH_DIR/plugins/$1/$1.plugin.zsh" ]
}

# ZSH_THEME="spaceship" resolves to $ZSH_CUSTOM/themes/spaceship.zsh-theme.
if found_theme spaceship; then
  :
elif want "$CUSTOM/themes/spaceship-prompt" spaceship.zsh-theme spaceship-prompt/spaceship-prompt; then
  link="$CUSTOM/themes/spaceship.zsh-theme"
  if [ ! -f "$link" ]; then
    case "$MODE" in
      check) echo "missing: $link"; missing=$((missing + 1)) ;;
      dry-run) echo "would link $link -> spaceship-prompt/spaceship.zsh-theme" ;;
      *) ln -sfn spaceship-prompt/spaceship.zsh-theme "$link" && echo "    linked $link" ;;
    esac
  fi
fi

# Each plugin oh-my-zsh loads as $ZSH_CUSTOM/plugins/<name>/<name>.plugin.zsh.
for p in jeffreytse/zsh-vi-mode \
         spaceship-prompt/spaceship-vi-mode \
         zsh-users/zsh-autosuggestions \
         zsh-users/zsh-syntax-highlighting; do
  name=${p#*/}
  found_plugin "$name" || want "$CUSTOM/plugins/$name" "$name.plugin.zsh" "$p"
done

if [ "$missing" -ne 0 ]; then
  [ "$MODE" = check ] && echo "fix: ~/.local/bin/dotfiles-zsh-setup.sh"
  exit 1
fi
[ "$MODE" = install ] && echo "==> zsh: oh-my-zsh, spaceship and plugins present"
exit 0
