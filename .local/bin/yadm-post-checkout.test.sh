#!/usr/bin/env bash
# Tests for yadm-post-checkout.sh. Run: bash .local/bin/yadm-post-checkout.test.sh
# A yadm-shaped repo (git dir apart, core.worktree = $HOME), checked out
# without CLAUDE.md and the hook linked in, as bootstrap does: CLAUDE.md stays
# out across a pull; worktrees that existed keep it; a new worktree, from
# either route, gets it back, and $HOME stays sparse.
set -uo pipefail

HK="$(cd "$(dirname "$0")" && pwd)/yadm-post-checkout.sh"
pass=0; fail=0
S=$(mktemp -d); trap 'rm -rf "$S"' EXIT
export HOME="$S/home"; mkdir -p "$HOME/.local/bin"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid

ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL: $1"; }
present() { [ -e "$1" ] && ok || bad "expected $1"; }
absent()  { [ -e "$1" ] && bad "did not expect $1" || ok; }

# --- origin, and a yadm-shaped clone of it ----------------------------------
O="$S/origin"; git init -q -b main "$O"; mkdir -p "$O/.claude"
echo conv > "$O/CLAUDE.md"; echo so > "$O/.claude/CLAUDE.md"; echo b > "$O/.bashrc"; echo agents > "$O/AGENTS.md"
mkdir -p "$O/.github/workflows"; echo w > "$O/.github/workflows/ci.yml"; echo f > "$O/.github/FUNDING.yml"
git -C "$O" add CLAUDE.md AGENTS.md .claude/CLAUDE.md .bashrc .github/workflows/ci.yml .github/FUNDING.yml; git -C "$O" commit -q -m init
R="$S/repo.git"; git clone -q --bare "$O" "$R"
G=(git --git-dir="$R")
"${G[@]}" config core.bare false; "${G[@]}" config core.worktree "$HOME"
"${G[@]}" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
"${G[@]}" fetch -q; "${G[@]}" checkout -q -f -B main origin/main
mkdir -p "$S/bin"; printf '#!/bin/sh\nexec git --git-dir="%s" "$@"\n' "$R" > "$S/bin/yadm"; chmod +x "$S/bin/yadm"
export PATH="$S/bin:$PATH"

present "$HOME/CLAUDE.md"
yadm worktree add -q "$S/old" -b old 2>/dev/null

# --- what bootstrap does ----------------------------------------------------
ln -s "$HK" "$R/hooks/post-checkout"
(cd "$HOME" && yadm sparse-checkout set --no-cone '/*' '!/CLAUDE.md' '!/AGENTS.md' '!/.github/' '/.github/FUNDING.yml') || bad "sparse-checkout set failed"
absent "$HOME/CLAUDE.md"; present "$HOME/.claude/CLAUDE.md"; present "$HOME/.bashrc"
absent "$HOME/.github/workflows/ci.yml"; present "$HOME/.github/FUNDING.yml"
[ -z "$(yadm status --short -uno)" ] && ok || bad "status not clean after install"
present "$S/old/CLAUDE.md"

# --- a pull that changes CLAUDE.md keeps it out ------------------------------
echo conv2 > "$O/CLAUDE.md"; echo b2 > "$O/.bashrc"
git -C "$O" add CLAUDE.md .bashrc; git -C "$O" commit -q -m two
(cd "$HOME" && yadm fetch -q && yadm merge -q --ff-only origin/main) || bad "ff merge failed"
absent "$HOME/CLAUDE.md"; [ "$(cat "$HOME/.bashrc")" = b2 ] && ok || bad ".bashrc not updated"
absent "$HOME/.github/workflows/ci.yml"; present "$HOME/.github/FUNDING.yml"

# --- new worktrees, both routes, get the whole tree --------------------------
(cd "$HOME" && yadm worktree add -q "$HOME/.claude/worktrees/a" -b a) 2>/dev/null
present "$HOME/.claude/worktrees/a/CLAUDE.md"; present "$HOME/.claude/worktrees/a/.github/workflows/ci.yml"
git --git-dir="$R" worktree add -q "$S/b" -b b 2>/dev/null
present "$S/b/CLAUDE.md"
absent "$HOME/CLAUDE.md"

[ "$(git --git-dir="$R" config --get core.sparseCheckout)" = true ] && ok || bad "$HOME no longer sparse"

# --- and the next pull that changes CLAUDE.md still keeps it out -------------
echo conv3 > "$O/CLAUDE.md"; git -C "$O" commit -q -am three
(cd "$HOME" && yadm fetch -q && yadm merge -q --ff-only origin/main) || bad "ff merge after worktree adds failed"
absent "$HOME/CLAUDE.md"

# --- bootstrap installs it: hook, then sparse; idempotent; a foreign hook stays
BOOT="$(cd "$(dirname "$0")/../.." && pwd)/.config/yadm/bootstrap"
rm "$R/hooks/post-checkout"; (cd "$HOME" && yadm sparse-checkout disable) >/dev/null 2>&1
present "$HOME/CLAUDE.md"
cp "$HK" "$HOME/.local/bin/yadm-post-checkout.sh"
(cd "$HOME" && sh "$BOOT") >/dev/null 2>&1 || bad "bootstrap failed"
absent "$HOME/CLAUDE.md"; absent "$HOME/AGENTS.md"; absent "$HOME/.github/workflows/ci.yml"; present "$HOME/.github/FUNDING.yml"
[ "$(readlink "$R/hooks/post-checkout")" = "$HOME/.local/bin/yadm-post-checkout.sh" ] && ok || bad "bootstrap did not link the hook"
(cd "$HOME" && sh "$BOOT") >/dev/null 2>&1 && ok || bad "second bootstrap failed"
# A global core.hooksPath must not move where bootstrap links the hook.
rm "$R/hooks/post-checkout"; (cd "$HOME" && yadm sparse-checkout disable) >/dev/null 2>&1
(cd "$HOME" && GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$S/global-hooks" sh "$BOOT") >/dev/null 2>&1
[ "$(readlink "$R/hooks/post-checkout")" = "$HOME/.local/bin/yadm-post-checkout.sh" ] && ok || bad "bootstrap followed core.hooksPath"
absent "$S/global-hooks/post-checkout"; absent "$HOME/CLAUDE.md"
# And a new worktree gets CLAUDE.md through the real dispatcher, not around it.
GH="$(cd "$(dirname "$BOOT")/../.." && pwd)/.githooks"
(cd "$HOME" && GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$GH" yadm worktree add -q "$S/d" -b d) 2>/dev/null
present "$S/d/CLAUDE.md"; absent "$HOME/CLAUDE.md"
(cd "$HOME" && yadm worktree add -q "$S/c" -b c) 2>/dev/null; present "$S/c/CLAUDE.md"
rm "$R/hooks/post-checkout"; echo '#!/bin/sh' > "$R/hooks/post-checkout"
(cd "$HOME" && yadm sparse-checkout disable) >/dev/null 2>&1
(cd "$HOME" && sh "$BOOT") >/dev/null 2>&1
[ "$(cat "$R/hooks/post-checkout")" = '#!/bin/sh' ] && ok || bad "bootstrap clobbered a foreign hook"
present "$HOME/CLAUDE.md"
rm "$R/hooks/post-checkout"; ln -s "$S/gone" "$R/hooks/post-checkout"
(cd "$HOME" && sh "$BOOT") >/dev/null 2>&1
[ "$(readlink "$R/hooks/post-checkout")" = "$S/gone" ] && ok || bad "bootstrap replaced a dangling foreign link"
present "$HOME/CLAUDE.md"

# --- no hook script: nothing linked, CLAUDE.md stays; run from outside $HOME
rm "$R/hooks/post-checkout" "$HOME/.local/bin/yadm-post-checkout.sh"
(cd "$S" && sh "$BOOT") >/dev/null 2>&1 || bad "bootstrap without the hook script failed"
absent "$R/hooks/post-checkout"; present "$HOME/CLAUDE.md"
cp "$HK" "$HOME/.local/bin/yadm-post-checkout.sh"
(cd "$S" && sh "$BOOT") >/dev/null 2>&1 || bad "bootstrap from outside \$HOME failed"
absent "$HOME/CLAUDE.md"

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
