#!/bin/sh
# Every five minutes from cron: pull $HOME (yadm), the ~/.claude clone and
# the plugins we dogfood, each `pull --ff-only --autostash`, the same command
# the dotsync and claudesync aliases run by hand. Never rebases or merges
# histories. One guard, for running with nobody watching: git exits 0 when
# the autostash re-apply conflicts and leaves the markers live, so a pull
# that ends with unmerged paths gets upstream's copy of those files checked
# out (valid) and the local edits stay in the stash, named in the status.
# A failed outcome starts with "skipped", which the brief keys on.
# A pull that moves ~/.claude on main runs its bin/self-check --offline; exit
# 1-3 twice resets it --keep to the prior commit and holds it there (rm
# $STATE/claude-hold to retry) until origin/main moves past the bad one.
#
#   dotfiles-sync.sh            run once (what cron calls)
#   dotfiles-sync.sh --install  install the cron jobs (cron-jobs install)
#   dotfiles-sync.sh --status   print the last result and exit
#
# The result is one line in $STATE/last, which the Claude SessionStart brief
# reads, and in syslog (tag dotfiles-sync). Exits 0, except in the two states
# where ~/.claude is left on a commit self-check did not clear and only a hand
# can settle it: the --keep reset refused, and self-check unable to run (exit
# outside 1-3, which is checked again each run until it passes). There it prints
# that one line on stderr and exits 10, the "ran fine, something needs a hand"
# code cron-jobs run records and cron-jobs status shows, after everything else
# has run and the status line is written.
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

cg() { git -C "$HOME/.claude" "$@" 2>/dev/null; }
HOLD="$STATE/claude-hold"
UNCHECKED="$STATE/claude-unchecked"  # "post pre": HEAD is a move self-check could not vet
NEEDS_A_HAND=10  # cron-jobs' "ran fine, something needs a hand"
check() { env -u CLAUDE_CODE_SESSION_ID "$HOME/.claude/bin/self-check" --offline >/dev/null 2>&1; }
held() { # the status phrase while the hold stands
  read -r bad pre < "$HOLD"; b=$(cg rev-parse --short "$bad"); p=$(cg rev-parse --short "$pre")
  if [ "$(cg rev-parse HEAD)" = "$bad" ]; then echo "claude: skipped: self-check failed at $b, still checked out: git reset --keep $p refused (local edits in files it changes); run ~/.claude/bin/self-check, then that reset by hand"; return $NEEDS_A_HAND
  else echo "claude: skipped: self-check failed at $b; held at $(cg rev-parse --short HEAD) until origin/main moves past it (run ~/.claude/bin/self-check to see why; rm $HOLD to retry now)"; fi
}
sync_claude() {
  if [ -s "$HOLD" ]; then
    read -r bad _ < "$HOLD"; cg fetch -q >/dev/null
    if [ "$(cg rev-parse -q --verify '@{u}')" = "$bad" ]; then held; return; fi
    rm -f "$HOLD"
  fi
  pre=$(cg rev-parse HEAD); out=$(pull claude cg); post=$(cg rev-parse HEAD)
  if [ -s "$UNCHECKED" ]; then  # still on a move never vetted: vet it again, loud until it is
    read -r unvetted before < "$UNCHECKED"
    if [ "$post" = "$unvetted" ]; then pre=$before; else rm -f "$UNCHECKED"; fi
  fi
  if [ "$pre" = "$post" ] || [ "$(cg symbolic-ref -q --short HEAD)" != main ]; then echo "$out"; return; fi
  check || check; rc=$?  # a second run, so one flake rolls nothing back
  case $rc in
  0) rm -f "$UNCHECKED"; echo "$out, self-check ok" ;;
  1|2|3) rm -f "$UNCHECKED"; echo "$post $pre" > "$HOLD"; cg reset -q --keep "$pre" >/dev/null; s=; case $out in *"git stash") s="; ${out#claude: }" ;; esac
     h=$(held); hrc=$?; echo "$h$s"; return $hrc ;;
  *) echo "$post $pre" > "$UNCHECKED"; echo "$out, self-check could not run (exit $rc), not rolled back"; return $NEEDS_A_HAND ;;
  esac
}

msg=$(pull dotfiles yadm); yadm alt >/dev/null 2>&1
# The pull may have changed ~/.config/jobs; re-install the crontab block.
"$HOME/.local/bin/cron-jobs" install --quiet >/dev/null 2>&1 || msg="$msg; cron-jobs: install failed, run ~/.local/bin/cron-jobs install by hand"
need=0
if [ -d "$HOME/.claude/.git" ]; then
  c=$(sync_claude); need=$?; msg="$msg; $c"
  [ "$need" -eq "$NEEDS_A_HAND" ] && echo "dotfiles-sync: $c" >&2
fi
for p in ${SYNC_PLUGINS-languette@languette}; do
  if claude plugin marketplace update "${p#*@}" >/dev/null 2>&1 && claude plugin update "$p" </dev/null >/dev/null 2>&1
  then msg="$msg; ${p%@*}: current"; else msg="$msg; ${p%@*}: update failed, run claude plugin update $p by hand"; fi
done
printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$msg" > "$STATE/last"
command -v logger >/dev/null 2>&1 && logger -t dotfiles-sync "$msg"
[ "$need" -eq "$NEEDS_A_HAND" ] && exit "$NEEDS_A_HAND"
exit 0
