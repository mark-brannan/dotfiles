#!/bin/sh
# Tests for .profile, .zprofile, .zshenv and shell-parity: the same environment
# in every shell, nothing printed, no repeats in PATH, ~/.claude/bin first.
# And for the claude wrapper in .bashrc and .zshrc: which token it loads.
# Run: sh .local/bin/shell-profile.test.sh   (~1 s, no network, an invented HOME)
# A shell this machine lacks is skipped by name; CI has all of them.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$HERE/../.."
pass=0; fail=0; W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL: $1"; }
eq()  { [ "$1" = "$2" ] && ok || bad "$3: expected '$2', got '$1'"; }
have() { command -v "$1" >/dev/null 2>&1 || { echo "skipped: no $1 here"; return 1; }; }

# A space in HOME, so a missing quote shows.
H="$W/a home"; B="$H/.claude/bin:$H/.local/bin:$H/bin:$H/.elan/bin:$H/.npm-global/bin"
mkdir -p "$H/.claude/bin" "$H/.local/bin" "$H/bin" "$H/.elan/bin" "$H/.npm-global/bin" "$H/.config/sops/age"
: > "$H/.config/sops/age/keys.txt"
cp "$ROOT/.profile" "$ROOT/.zprofile" "$ROOT/.zshenv" "$H/"
printf 'case $- in *i*) ;; *) return ;; esac\n' > "$H/.bashrc"
for c in "$H/.claude/bin/gh" "$H/.local/bin/gh"; do printf '#!/bin/sh\n' > "$c"; chmod +x "$c"; done

BASE=/usr/bin:/bin
Z=$(command -v zsh) && case "$Z" in /usr/bin/*|/bin/*) ;; *) BASE="${Z%/*}:$BASE" ;; esac
clean() { env -i HOME="$H" PATH="$BASE" "$@" 2>&1; }
# shellcheck disable=SC2016  # expanded by the shell under test
SHOW='echo "$PATH"; echo "$PATH" | tr : "\n" | grep "^$HOME" | sort | uniq -d; command -v gh; echo "$SOPS_AGE_KEY_FILE $CLAUDE_CODE_TMPDIR $NPM_CONFIG_PREFIX"; command -v path_remove path_prepend path_append; :'
REF=""
same() { # label, command... : the first shell sets the reference
  label=$1; shift; out=$(clean "$@" "$SHOW")
  rest=$(echo "$out" | sed 1d)  # the system's own files add to the end of PATH
  if [ -z "$REF" ]; then REF=$rest; else eq "$rest" "$REF" "$label"; fi
  case "$out" in "$B:"*) ok ;; *) bad "$label: PATH does not start with our directories in order: $out" ;; esac
  eq "$(echo "$out" | sed -n 2p)" "$H/.claude/bin/gh" "$label: gh is the wrapper"
}
# shellcheck disable=SC2016
twice='. "$HOME/.profile"; . "$HOME/.profile"; '
have dash && { SAVED=$SHOW; SHOW="$twice$SAVED"; same "dash, read twice" dash -c; SHOW=$SAVED; }
have bash && same "bash -lc" bash -lc
if have zsh; then
  same "zsh -lc" zsh -lc
  same "zsh -c" zsh -c
  # .profile's sh mode must not leak into the zsh that read it
  # shellcheck disable=SC2016
  eq "$(clean zsh -lc 'emulate; x="a b"; print -l $x')" "$(printf 'zsh\na b')" "zsh stays zsh"
  # a PATH set on purpose survives a zsh started below a login shell
  # shellcheck disable=SC2016
  eq "$(clean zsh -lc 'PATH=/guard:$PATH zsh -c "print \${PATH%%:*}"')" /guard "nested zsh -c keeps PATH"
fi

# ~/.npm-global/bin: listed before npm has made it, and never where nvm is in use
N="$W/npm home"; mkdir -p "$N"; cp "$ROOT/.profile" "$N/"
# shellcheck disable=SC2016  # expanded by the shell under test
npm_path() { env -i HOME="$N" PATH="$BASE" sh -c '. "$HOME/.profile"; echo ":$PATH:"' 2>&1; }
case "$(npm_path)" in *":$N/.npm-global/bin:"*) ok ;; *) bad "no nvm: npm-global/bin is on PATH before it exists" ;; esac
mkdir -p "$N/.nvm" "$N/.npm-global/bin"
case "$(npm_path)" in *":$N/.npm-global/bin:"*) bad "nvm: npm-global/bin stays off PATH" ;; *) ok ;; esac

# the claude wrapper: a saved login wins over the long-lived token
C="$W/claude home"; mkdir -p "$C/bin" "$C/.claude" "$C/.config/secrets"
# shellcheck disable=SC2016  # expanded by the fake claude
printf '#!/bin/sh\necho "${CLAUDE_CODE_OAUTH_TOKEN:-none} ${GITHUB_PERSONAL_ACCESS_TOKEN:-none} $*"\n' > "$C/bin/claude"; chmod +x "$C/bin/claude"
echo 'export CLAUDE_CODE_OAUTH_TOKEN=long' > "$C/.config/secrets/claude-token.env"
echo 'GITHUB_PERSONAL_ACCESS_TOKEN=gh' > "$C/.config/secrets/github-token.env"
wrapped() { # shell, rc file, [VAR=value], [OSTYPE]
  env -i HOME="$C" PATH="$C/bin:$BASE" ${3:+"$3"} "$1" -c "OSTYPE=${4:-linux-gnu}; $(sed -n '/^claude() {/,/^}/p' "$ROOT/$2")
claude a 'b c'; echo \"\${CLAUDE_CODE_OAUTH_TOKEN:-clean}\"" 2>&1; }
for pair in bash:.bashrc zsh:.zshrc; do
  s=${pair%%:*}; have "$s" || continue
  rm -f "$C/.claude/.credentials.json"
  eq "$(wrapped "$s" "${pair#*:}")" "$(printf 'long gh a b c\nclean')" "$s: no login, the token loads"
  echo '{"mcpOAuth":{}}' > "$C/.claude/.credentials.json"
  eq "$(wrapped "$s" "${pair#*:}")" "$(printf 'long gh a b c\nclean')" "$s: a file with no Claude login, the token loads"
  echo '{"claudeAiOauth":{}}' > "$C/.claude/.credentials.json"
  eq "$(wrapped "$s" "${pair#*:}")" "$(printf 'none gh a b c\nclean')" "$s: a saved login wins"
  rm -f "$C/.claude/.credentials.json"  # a Mac: the login is in the Keychain
  printf '#!/bin/sh\necho "{\\"claudeAiOauth\\":{}}"\n' > "$C/bin/security"; chmod +x "$C/bin/security"
  eq "$(wrapped "$s" "${pair#*:}" "" darwin24)" "$(printf 'none gh a b c\nclean')" "$s: a Keychain login wins"
  eq "$(wrapped "$s" "${pair#*:}" SSH_CONNECTION=x darwin24)" "$(printf 'long gh a b c\nclean')" "$s: over SSH the Keychain is locked, the token loads"
  printf '#!/bin/sh\necho "{\\"mcpOAuth\\":{}}"\n' > "$C/bin/security"
  eq "$(wrapped "$s" "${pair#*:}" "" darwin24)" "$(printf 'long gh a b c\nclean')" "$s: a Keychain item with no Claude login, the token loads"
  printf '#!/bin/sh\nexit 44\n' > "$C/bin/security"
  eq "$(wrapped "$s" "${pair#*:}" "" darwin24)" "$(printf 'long gh a b c\nclean')" "$s: no Keychain login, the token loads"
done

if have bash && have zsh; then
  parity() { HOME="$H" PARITY_PATH="$BASE" sh "$HERE/shell-parity"; }
  out=$(parity 2>&1); eq "$? $out" "0 " "shell-parity: silent when the shells agree"
  echo 'export CLAUDE_CODE_TMPDIR=/elsewhere' >> "$H/.zprofile"
  out=$(parity 2>&1); eq "$?" 1 "shell-parity: exits 1 on a difference"
  case "$out" in *"zsh -lc"*"> CLAUDE_CODE_TMPDIR=/elsewhere"*) ok ;; *) bad "shell-parity names the difference: $out" ;; esac
fi

echo "$pass passed, $fail failed"; [ "$fail" -eq 0 ]
