#!/bin/sh
# Tests for dotfiles-zsh-setup.sh: --check names every missing piece and
# changes nothing, an install clones all six and links the theme, a re-run
# clones nothing, a foreign directory in a clone's place is left alone, a
# failed oh-my-zsh clone stops before anything lands inside $ZSH, --dry-run
# writes nothing, and an unknown flag is a usage error.
# Run: sh .local/bin/dotfiles-zsh-setup.test.sh   (~2 s, no network: local repos)
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; S="$HERE/dotfiles-zsh-setup.sh"
pass=0; fail=0; W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL: $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/    /'; }
eq()  { [ "$1" = "$2" ] && ok || bad "$3: expected '$2', got '$1'"; }

# A local stand-in for each GitHub repo, holding the one file the script checks.
mkrepo() {
  src="$W/src/$1"; mkdir -p "$src"; : > "$src/$2"
  git -C "$src" init -q && git -C "$src" add . &&
    git -C "$src" -c user.name=t -c user.email=t@t commit -qm init &&
    git clone -q --bare "$src" "$W/remote/$1.git"
}
mkrepo ohmyzsh/ohmyzsh oh-my-zsh.sh
mkrepo spaceship-prompt/spaceship-prompt spaceship.zsh-theme
for p in jeffreytse/zsh-vi-mode spaceship-prompt/spaceship-vi-mode \
         zsh-users/zsh-autosuggestions zsh-users/zsh-syntax-highlighting; do
  mkrepo "$p" "${p#*/}.plugin.zsh"
done

# env -u: oh-my-zsh exports ZSH in a live shell, which would point the script
# at the real one.
run() { h=$1; shift; mkdir -p "$W/$h"; env -u ZSH -u ZSH_CUSTOM HOME="$W/$h" DOTFILES_ZSH_GIT_BASE="file://$W/remote" sh "$S" "$@" 2>&1; }

out=$(run a --check); rc=$?
eq "$rc" 1 "--check on an empty home exits 1"
eq "$(echo "$out" | grep -c '^missing:')" 6 "--check names all six pieces"
[ -e "$W/a/.oh-my-zsh" ] && bad "--check created something" || ok

out=$(run a --dry-run); rc=$?
eq "$rc" 0 "--dry-run exits 0"
eq "$(echo "$out" | grep -c '^would clone')" 6 "--dry-run lists six clones"
[ -e "$W/a/.oh-my-zsh" ] && bad "--dry-run created something" || ok

out=$(run a); rc=$?
eq "$rc" 0 "install exits 0"
C="$W/a/.oh-my-zsh/custom"
for f in "$W/a/.oh-my-zsh/oh-my-zsh.sh" "$C/themes/spaceship.zsh-theme" \
         "$C/plugins/zsh-vi-mode/zsh-vi-mode.plugin.zsh" \
         "$C/plugins/spaceship-vi-mode/spaceship-vi-mode.plugin.zsh" \
         "$C/plugins/zsh-autosuggestions/zsh-autosuggestions.plugin.zsh" \
         "$C/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.plugin.zsh"; do
  [ -f "$f" ] && ok || bad "install leaves $f" "$out"
done
eq "$(readlink "$C/themes/spaceship.zsh-theme")" spaceship-prompt/spaceship.zsh-theme "theme link is relative"

out=$(run a); rc=$?
eq "$rc" 0 "a re-run exits 0"
echo "$out" | grep -q cloned && bad "a re-run clones nothing" "$out" || ok
out=$(run a --check); rc=$?
eq "$rc" 0 "--check after install exits 0"
eq "$out" "" "--check after install is silent"

# Someone else's directory where a plugin goes: named, untouched, exit 1.
mkdir -p "$W/b/.oh-my-zsh/custom/plugins/zsh-vi-mode"; echo mine > "$W/b/.oh-my-zsh/custom/plugins/zsh-vi-mode/note"
: > "$W/b/.oh-my-zsh/oh-my-zsh.sh"
out=$(run b); rc=$?
eq "$rc" 1 "a foreign directory fails the run"
echo "$out" | grep -q 'zsh-vi-mode exists but has no zsh-vi-mode.plugin.zsh; left alone' && ok || bad "names the foreign directory" "$out"
eq "$(cat "$W/b/.oh-my-zsh/custom/plugins/zsh-vi-mode/note")" mine "the foreign directory is untouched"
[ -f "$W/b/.oh-my-zsh/custom/plugins/zsh-autosuggestions/zsh-autosuggestions.plugin.zsh" ] && ok || bad "the other plugins still install" "$out"

# Set up by hand elsewhere oh-my-zsh looks (theme in its own dir with a link
# at custom/, plugins under $ZSH/plugins): found, nothing cloned, --check silent.
D="$W/d/.oh-my-zsh"; mkdir -p "$D/custom/themes/spaceship" "$D/plugins/zsh-vi-mode" "$D/plugins/spaceship-vi-mode"
: > "$D/oh-my-zsh.sh"; : > "$D/custom/themes/spaceship/spaceship.zsh-theme"
ln -s spaceship/spaceship.zsh-theme "$D/custom/themes/spaceship.zsh-theme"
: > "$D/plugins/zsh-vi-mode/zsh-vi-mode.plugin.zsh"; : > "$D/plugins/spaceship-vi-mode/spaceship-vi-mode.plugin.zsh"
out=$(run d --check); rc=$?
eq "$(echo "$out" | grep -c '^missing:')" 2 "--check counts only the two plugins found nowhere"
out=$(run d); rc=$?
eq "$rc" 0 "install around hand-placed pieces exits 0"
[ -e "$D/custom/themes/spaceship-prompt" ] && bad "a found theme is not cloned again" "$out" || ok
[ -e "$D/custom/plugins/zsh-vi-mode" ] && bad "a plugin under \$ZSH/plugins is not cloned again" "$out" || ok
[ -f "$D/custom/plugins/zsh-autosuggestions/zsh-autosuggestions.plugin.zsh" ] && ok || bad "the missing plugins still install" "$out"

# oh-my-zsh unreachable: nothing lands inside $ZSH to block the next attempt.
out=$(mkdir -p "$W/c"; env -u ZSH -u ZSH_CUSTOM HOME="$W/c" DOTFILES_ZSH_GIT_BASE="file://$W/nowhere" sh "$S" 2>&1); rc=$?
eq "$rc" 1 "a failed oh-my-zsh clone exits 1"
[ -e "$W/c/.oh-my-zsh/custom" ] && bad "nothing is cloned into \$ZSH after oh-my-zsh fails" "$out" || ok

out=$(sh "$S" --bogus 2>&1); rc=$?
eq "$rc" 2 "an unknown flag is a usage error"

echo "dotfiles-zsh-setup tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
