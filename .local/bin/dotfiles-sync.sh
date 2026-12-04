#!/bin/sh
# Every five minutes from cron: pull $HOME (yadm), the ~/.claude clone and
# the plugins we dogfood, each `pull --ff-only --autostash`, the same command
# the dotsync and claudesync aliases run by hand. Never rebases or merges
# histories. One guard, for running with nobody watching: git exits 0 when
# the autostash re-apply conflicts and leaves the markers live, so a pull
# that ends with unmerged paths gets upstream's copy of those files checked
# out (valid) and the local edits stay in the stash, named in the status.
# A failed outcome starts with "skipped", which the brief keys on.
#
# After a pull that moves ~/.claude on main, ~/.claude/bin/self-check runs
# (--offline, no session). Exit 1-3 twice running, its own failure codes,
# puts the clone back with `git reset --keep` (never --hard: local edits stay)
# and writes $STATE/claude-hold, "<bad sha> <prior sha>". While the hold's
# bad sha is still origin/main, ~/.claude is not pulled; once origin/main
# moves, the hold goes and the next commit gets the same check. Any other
# exit (no python3, a timeout) is named and changes nothing. rm the hold to
# retry now.
#
#   dotfiles-sync.sh            run once (what cron calls)
#   dotfiles-sync.sh --install  install the cron jobs (cron-jobs install)
#   dotfiles-sync.sh --status   print the last result and exit
#
# Always exits 0. The result is one line in $STATE/last, which the Claude
# SessionStart brief reads, and in syslog (tag dotfiles-sync).
set -u
PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
STATE="$HOME/.local/state/dotfiles-sync"; mkdir -p "$STATE"

case "${1:-}" in
--status)  cat "$STATE/last" 2>/dev/null || echo "never run"; exit 0 ;;
--install) "$HOME/.local/bin/cron-jobs" install; exit 0 ;;
'') ;;
*) echo "usage: dotfiles-sync.sh [--install|--status]" >&2; exit 0 ;;
esac

# pull NAME GITCMD...: one repo's result, as a phrase
pull() {
  name=$1; shift
  "$@" pull --ff-only --autostash -q >/dev/null 2>&1 || { echo "$name: skipped: pull failed (diverged, offline?), pull by hand"; return; }
  u=$("$@" diff --name-only --diff-filter=U 2>/dev/null | paste -sd' ' -)
  if [ -n "$u" ]; then
    # shellcheck disable=SC2086  # tracked paths here carry no whitespace
    "$@" checkout -q HEAD -- $u 2>/dev/null
    echo "$name: skipped your edits to $u: they conflicted with upstream and are in git stash"
  else
    echo "$name: current at $("$@" rev-parse --short HEAD 2>/dev/null)"
  fi
}

HOLD="$STATE/claude-hold"
cg() { git -C "$HOME/.claude" "$@"; }
short() { cg rev-parse --short "$1" 2>/dev/null || echo "$1"; }

# held: the status phrase while the hold stands
held() {
  read -r bad pre < "$HOLD"
  if [ "$(cg rev-parse HEAD 2>/dev/null)" = "$bad" ]; then
    echo "claude: skipped: self-check failed at $(short "$bad"), still checked out: git reset --keep $(short "$pre") refused (local edits in files it changes); run ~/.claude/bin/self-check, then that reset by hand"
  else
    echo "claude: skipped: self-check failed at $(short "$bad"); held at $(short HEAD) until origin/main moves past it (run ~/.claude/bin/self-check to see why; rm $HOLD to retry now)"
  fi
}

# selfcheck: its exit as cron sees it, with no session and no fetch
selfcheck() {
  t=; command -v timeout >/dev/null 2>&1 && t="timeout 60"
  # shellcheck disable=SC2086  # $t is empty or two words
  env -u CLAUDE_CODE_SESSION_ID $t "$HOME/.claude/bin/self-check" --offline >/dev/null 2>&1
}

sync_claude() {
  if [ -s "$HOLD" ]; then
    read -r bad _ < "$HOLD"
    cg fetch -q >/dev/null 2>&1
    if [ "$(cg rev-parse -q --verify '@{u}' 2>/dev/null)" = "$bad" ]; then held; return; fi
    rm -f "$HOLD"
  fi
  pre=$(cg rev-parse HEAD 2>/dev/null)
  out=$(pull claude cg)
  post=$(cg rev-parse HEAD 2>/dev/null)
  if [ "$pre" = "$post" ] || [ "$(cg symbolic-ref -q --short HEAD)" != main ]; then echo "$out"; return; fi
  [ -x "$HOME/.claude/bin/self-check" ] || { echo "$out, not checked (no bin/self-check)"; return; }
  selfcheck; rc=$?
  case $rc in 1|2|3) selfcheck; rc=$? ;; esac  # a second run, so one flake rolls nothing back
  case $rc in
  0) echo "$out, self-check ok" ;;
  1|2|3) echo "$post $pre" > "$HOLD"; cg reset -q --keep "$pre" >/dev/null 2>&1; held ;;
  *) echo "$out, self-check could not run (exit $rc), not rolled back" ;;
  esac
}

msg=$(pull dotfiles yadm); yadm alt >/dev/null 2>&1
# The pull may have changed ~/.config/jobs; re-install the crontab block.
"$HOME/.local/bin/cron-jobs" install --quiet >/dev/null 2>&1 || msg="$msg; cron-jobs: install failed, run ~/.local/bin/cron-jobs install by hand"
[ -d "$HOME/.claude/.git" ] && msg="$msg; $(sync_claude)"
for p in ${SYNC_PLUGINS-languette@languette}; do
  if claude plugin marketplace update "${p#*@}" >/dev/null 2>&1 && claude plugin update "$p" </dev/null >/dev/null 2>&1
  then msg="$msg; ${p%@*}: current"; else msg="$msg; ${p%@*}: update failed, run claude plugin update $p by hand"; fi
done
printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$msg" > "$STATE/last"
command -v logger >/dev/null 2>&1 && logger -t dotfiles-sync "$msg"
exit 0
