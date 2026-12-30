#!/bin/sh
# Tests for dotfiles-sync.sh: each repo pulled ff-only with autostash; a
# clean carry-over of a dirty file; a conflicted re-apply made valid again
# with the edits kept in the stash; a diverged clone left alone; a plugin
# update that fails, named; the crontab left to cron-jobs install; self-check
# after a ~/.claude move, with rollback and hold, and the two states that need a
# hand (reset refused, self-check unable to run) exiting 10 with a stderr line;
# drift in $HOME, reported after a grace period and left as found. Run: sh .local/bin/dotfiles-sync.test.sh
# Fake homes and local bare repos, ~2 s wall, one core, no network.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; SYNC="$HERE/dotfiles-sync.sh"
pass=0; fail=0; W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME XDG_DATA_HOME GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
G="git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false -c init.defaultBranch=main"
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL: $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/    /'; }
has() { printf '%s' "$2" | grep -q -- "$1" && ok || bad "expected /$1/ in: $3" "$2"; }
eq()  { [ "$1" = "$2" ] && ok || bad "$3: expected '$2', got '$1'"; }

H="$W/home"; mkdir -p "$H/.local/bin" "$H/.local/share/yadm"
# yadm and claude stand-ins; the script resets PATH to $HOME/.local/bin first
printf '#!/bin/sh\n[ "$1" = alt ] && exit 0\nexec git --git-dir="$HOME/.local/share/yadm/repo.git" --work-tree="$HOME" "$@"\n' > "$H/.local/bin/yadm"
printf '#!/bin/sh\necho "$*" >> "$HOME/claude.log"\n[ -e "$HOME/plugin-broken" ] && exit 1\nexit 0\n' > "$H/.local/bin/claude"
printf '#!/bin/sh\necho "$*" >> "$HOME/cron-jobs.log"\n[ -e "$HOME/cron-jobs-broken" ] && exit 1\nexit 0\n' > "$H/.local/bin/cron-jobs"
chmod +x "$H/.local/bin/yadm" "$H/.local/bin/claude" "$H/.local/bin/cron-jobs"
Y() { HOME="$H" "$H/.local/bin/yadm" "$@"; }
seed() { # seed NAME: a bare repo with one commit, and NAME-up as a clone of it
  $G init -q --bare "$W/$1.git"; $G clone -q "$W/$1.git" "$W/$1-up" 2>/dev/null
  printf '{\n  "a": 1,\n  "b": 2,\n  "c": 3,\n  "d": 4,\n  "e": 5\n}\n' > "$W/$1-up/settings.json"
  $G -C "$W/$1-up" add -A; $G -C "$W/$1-up" commit -qm seed; $G -C "$W/$1-up" push -q origin main
}
seed dot; seed claude
Y init -q -b main; Y config core.bare false; Y config core.worktree "$H"; Y remote add origin "$W/dot.git"
Y fetch -q origin; Y reset -q --hard origin/main; Y branch -q --set-upstream-to=origin/main main
$G clone -q "$W/claude.git" "$H/.claude" 2>/dev/null
sync() { HOME="$H" sh "$SYNC" >/dev/null 2>&1; cat "$H/.local/state/dotfiles-sync/last"; }
# syncl: like sync, but sets rc (exit status), err (stderr) and out (the status line)
syncl() { HOME="$H" sh "$SYNC" >/dev/null 2>"$W/stderr"; rc=$?; err=$(cat "$W/stderr"); out=$(cat "$H/.local/state/dotfiles-sync/last"); }
up()   { printf '%s\n' "$2" > "$W/$1-up/settings.json"; $G -C "$W/$1-up" commit -qam up; $G -C "$W/$1-up" push -q origin main; }
C="$H/.claude"; cur() { $G -C "$W/claude-up" show HEAD:settings.json; }

# T1: level everywhere
out=$(sync); has "dotfiles: current at $($G -C "$W/dot-up" rev-parse --short HEAD); claude: current at $($G -C "$W/claude-up" rev-parse --short HEAD); languette: current" "$out" "T1 all current"
has 'plugin marketplace update languette' "$(cat "$H/claude.log")" "T1 marketplace refreshed"

# T2: both clones behind, clean: pulled
up dot "$(cur | sed 's/"e": 5/"e": 50/')"; up claude "$(cur | sed 's/"e": 5/"e": 50/')"
out=$(sync); eq "$(git -C "$C" rev-parse HEAD)" "$($G -C "$W/claude-up" rev-parse HEAD)" "T2 clone at upstream"
eq "$(Y rev-parse HEAD)" "$($G -C "$W/dot-up" rev-parse HEAD)" "T2 home at upstream"

# T3: a dirty settings.json the UI wrote (one hunk), upstream touched another: both land, no stash
cur | sed 's/"a": 1/"a": 10/' > "$C/settings.json"; up claude "$(cur | sed 's/"c": 3/"c": 30/')"
out=$(sync); has "claude: current at $($G -C "$W/claude-up" rev-parse --short HEAD)" "$out" "T3 pulled"
eq "$(cat "$C/settings.json")" "$(cur | sed 's/"a": 1/"a": 10/')" "T3 both edits live"
eq "$(git -C "$C" stash list | wc -l)" 0 "T3 nothing left in the stash"

# T4: the same hunk on both sides: upstream's valid file is live, the edit is in the stash, HEAD moved
cur | sed 's/"a": 1,/"a": 11,/' > "$C/settings.json"; up claude "$(cur | sed 's/"a": 1,/"a": 12,/')"
out=$(sync); has 'claude: skipped your edits to settings.json: they conflicted with upstream and are in git stash' "$out" "T4 named"
eq "$(cat "$C/settings.json")" "$(cur)" "T4 upstream copy live, no markers"
eq "$(git -C "$C" stash list | wc -l)" 1 "T4 edit kept in the stash"
eq "$(git -C "$C" rev-parse HEAD)" "$($G -C "$W/claude-up" rev-parse HEAD)" "T4 clone at upstream"
has '"a": 11' "$(git -C "$C" show 'stash@{0}:settings.json')" "T4 the stash holds the edit"
eq "$(git -C "$C" status --short | wc -l)" 0 "T4 tree clean"

# T5: a local commit: ff-only refuses, nothing moves, says so
echo '# local' >> "$C/CLAUDE.md"; git -C "$C" add CLAUDE.md; $G -C "$C" commit -qm local; up claude "$(cur | sed 's/"e": 50/"e": 5/')"
before=$(git -C "$C" rev-parse HEAD)
out=$(sync); has 'claude: skipped: pull failed (diverged, offline?), pull by hand' "$out" "T5 named"
eq "$(git -C "$C" rev-parse HEAD)" "$before" "T5 HEAD unmoved"
git -C "$C" reset -q --hard origin/main

# T6: a plugin update that fails is named; the other repos still report
touch "$H/plugin-broken"
out=$(sync); has 'languette: update failed, run claude plugin update languette@languette by hand' "$out" "T6 named"
has 'claude: current at' "$out" "T6 others still reported"

# T7: each run re-installs the jobs quietly; a failed install is named; --install delegates
eq "$(tail -n1 "$H/cron-jobs.log")" "install --quiet" "T7 sync re-installs jobs"
touch "$H/cron-jobs-broken"
out=$(sync); has 'cron-jobs: install failed, run ~/.local/bin/cron-jobs install by hand' "$out" "T7 failure named"
rm "$H/cron-jobs-broken"; HOME="$H" sh "$SYNC" --install >/dev/null 2>&1; rc=$?
eq "$(tail -n1 "$H/cron-jobs.log")" "install" "T7 --install delegates"; eq "$rc" 0 "T7 --install exits 0"

# T8-T16: self-check after a pull that moves ~/.claude. The stand-in ships in
# the clone, like the real one, and fails when its own commit carries BROKEN.
U="$W/claude-up"; HOLD="$H/.local/state/dotfiles-sync/claude-hold"; SC="$H/self-check.log"
mkdir -p "$U/bin"
printf '%s\n' '#!/bin/sh' 'echo "$* sid=${CLAUDE_CODE_SESSION_ID-unset}" >> "$HOME/self-check.log"' \
  '[ -e "$HOME/sc-flaky" ] && { rm "$HOME/sc-flaky"; exit 1; }' \
  '[ -e "$HOME/sc-exit" ] && exit "$(cat "$HOME/sc-exit")"' \
  '[ -e "$(dirname "$0")/../BROKEN" ] && exit 1; exit 0' > "$U/bin/self-check"
chmod +x "$U/bin/self-check"
commit() { $G -C "$U" add -A; $G -C "$U" commit -qm "$1"; $G -C "$U" push -q origin main; }
upsha() { $G -C "$U" rev-parse HEAD; }
runs() { [ -f "$SC" ] && wc -l < "$SC" | tr -d ' ' || echo 0; }
export CLAUDE_CODE_SESSION_ID=from-a-session

# T8: a good move: checked once, offline, outside any session; stays
commit 'add self-check'
out=$(sync); has "claude: current at $($G -C "$U" rev-parse --short HEAD), self-check ok" "$out" "T8 checked and named"
eq "$(git -C "$C" rev-parse HEAD)" "$(upsha)" "T8 clone at upstream"
eq "$(cat "$SC")" "--offline sid=unset" "T8 one run, --offline, no session"

# T9: no move: no check
out=$(sync); eq "$(runs)" 1 "T9 no move, no run"; has 'claude: current at' "$out" "T9 named"

# T10: a bad move: checked twice, put back with --keep, held; an unrelated edit survives
good=$(upsha); echo x > "$U/BROKEN"; commit 'break it'; bad=$(upsha)
cur | sed 's/"a": [0-9]*,/"a": 13,/' > "$C/settings.json"
out=$(sync); eq "$(git -C "$C" rev-parse HEAD)" "$good" "T10 clone put back"
eq "$(runs)" 3 "T10 checked twice before rolling back"
eq "$(cat "$HOLD")" "$bad $good" "T10 hold names bad and prior"
has "claude: skipped: self-check failed at $(git -C "$C" rev-parse --short "$bad"); held at $(git -C "$C" rev-parse --short "$good") until origin/main moves past it" "$out" "T10 named"
[ -e "$C/BROKEN" ] && bad "T10 bad commit's file still in the tree" || ok
has '"a": 13' "$(cat "$C/settings.json")" "T10 local edit kept"

# T11: still held while origin/main is the bad commit: no pull, no check
syncl; eq "$(git -C "$C" rev-parse HEAD)" "$good" "T11 still held"; eq "$(runs)" 3 "T11 no check"
has 'claude: skipped: self-check failed at' "$out" "T11 named"
eq "$rc" 0 "T11 a clean hold is not loud: exit"; eq "$err" "" "T11 a clean hold is not loud: stderr"

# T12: origin/main moves past: hold released, the fix pulled and checked
rm "$U/BROKEN"; commit 'fix it'
out=$(sync); eq "$(git -C "$C" rev-parse HEAD)" "$(upsha)" "T12 clone at the fix"
[ -e "$HOLD" ] && bad "T12 hold still there" || ok
has "claude: current at $($G -C "$U" rev-parse --short HEAD), self-check ok" "$out" "T12 named"
git -C "$C" checkout -q -- settings.json

# T13: one flaky failure, then a pass: nothing rolled back
touch "$H/sc-flaky"; up claude "$(cur | sed 's/"b": 2/"b": 20/')"
out=$(sync); eq "$(git -C "$C" rev-parse HEAD)" "$(upsha)" "T13 flake rolls nothing back"
[ -e "$HOLD" ] && bad "T13 no hold for a flake" || ok

# T14: self-check could not run (not its own failure code): named, not rolled back
echo 127 > "$H/sc-exit"; up claude "$(cur | sed 's/"b": 20/"b": 2/')"
syncl; eq "$(git -C "$C" rev-parse HEAD)" "$(upsha)" "T14 not rolled back"
has 'self-check could not run (exit 127), not rolled back' "$out" "T14 named"
eq "$rc" 10 "T14 loud: exit 10, needs a hand"
has '^dotfiles-sync: claude: .*self-check could not run (exit 127), not rolled back$' "$err" "T14 loud: one stderr line"
eq "$(printf '%s\n' "$err" | wc -l | tr -d ' ')" 1 "T14 loud: exactly one line"
n=$(runs); syncl; eq "$rc" 10 "T14 still loud on the next run, the move still unvetted"
has 'claude: current at .*self-check could not run (exit 127)' "$out" "T14 still loud: named"
eq "$(runs)" "$((n+2))" "T14 still loud: checked again (twice, as a flake guard)"
rm "$H/sc-exit"; syncl; eq "$rc" 0 "T14 vetted once self-check runs: exit 0"
has "claude: current at .*self-check ok" "$out" "T14 vetted: named"
[ -e "$H/.local/state/dotfiles-sync/claude-unchecked" ] && bad "T14 marker left after a pass" || ok

# T15: a bad commit touching a locally edited file: --keep refuses, the clone
# stays on it, held, and the status says to reset by hand
good=$(upsha); cur | sed 's/"a": [0-9]*,/"a": 14,/' > "$C/settings.json"
echo x > "$U/BROKEN"; cur | sed 's/"e": 5/"e": 51/' > "$U/settings.json"; commit 'break it again'; bad=$(upsha)
syncl; eq "$(git -C "$C" rev-parse HEAD)" "$bad" "T15 left on the bad commit"
has "still checked out: git reset --keep $(git -C "$C" rev-parse --short "$good") refused" "$out" "T15 named"
eq "$rc" 10 "T15 loud: exit 10, needs a hand"
has '^dotfiles-sync: claude: skipped: .*git reset --keep .* refused' "$err" "T15 loud: stderr line"
eq "$(printf '%s\n' "$err" | wc -l | tr -d ' ')" 1 "T15 loud: exactly one line"
syncl; eq "$rc" 10 "T15 still loud on the next run, while the hold stands"
has 'refused' "$err" "T15 still loud: stderr line"
has '"a": 14' "$(cat "$C/settings.json")" "T15 local edit kept"

# T16: an autostash conflict on a failing commit: put back, the stash still named
git -C "$C" checkout -q -- settings.json; rm "$U/BROKEN"; commit 'fix again'; sync >/dev/null
good=$(upsha); cur | sed 's/"a": [0-9]*,/"a": 15,/' > "$C/settings.json"
echo x > "$U/BROKEN"; cur | sed 's/"a": [0-9]*,/"a": 16,/' > "$U/settings.json"; commit 'break it a third time'
syncl; eq "$(git -C "$C" rev-parse HEAD)" "$good" "T16 put back"; eq "$rc" 0 "T16 put back is not loud: exit"; eq "$err" "" "T16 put back is not loud: stderr"
has 'held at .*; skipped your edits to settings.json: they conflicted with upstream and are in git stash' "$out" "T16 hold and stash both named"
unset CLAUDE_CODE_SESSION_ID

# T17-T20: drift in $HOME. age: make every standing drift older than the grace
D="$H/.local/state/dotfiles-sync/drift"
age() { sed 's/^[0-9]*/1000/' "$D" > "$D.aged"; mv "$D.aged" "$D"; }

# T17: clean: nothing to report, and an untracked file no shell reads at startup is none
echo x > "$H/.bash_logout"; echo x > "$H/.bash_history"
syncl; eq "$rc" 0 "T17 clean: exit"; eq "$err" "" "T17 clean: stderr"; eq "$(cat "$D")" "" "T17 nothing standing"

# T18: a tracked file differs from HEAD: quiet within the grace, then named on every run, left as found
echo 'edited by an installer' >> "$H/settings.json"; want=$(cat "$H/settings.json")
syncl; eq "$rc" 0 "T18 within grace: exit"; eq "$err" "" "T18 within grace: stderr"
age; syncl; eq "$rc" 10 "T18 past grace: needs a hand"
eq "$err" 'dotfile drift: ~/settings.json differs from HEAD (yadm diff HEAD -- settings.json)' "T18 one line"
syncl; eq "$rc" 10 "T18 still standing"; eq "$(cut -f1 "$D")" 1000 "T18 first-seen kept across runs"
eq "$(cat "$H/settings.json")" "$want" "T18 not reverted"
Y checkout -q HEAD -- settings.json
syncl; eq "$rc" 0 "T18 fixed: exit"; eq "$(cat "$D")" "" "T18 fixed: forgotten"

# T19: untracked startup files: each its own line; a staged edit is drift too
: > "$H/.bash_profile"; echo x > "$H/.bash_login"; echo x > "$H/.zlogin"
syncl; eq "$rc" 0 "T19 within grace"
age; syncl; eq "$rc" 10 "T19 needs a hand"
has '^dotfile drift: ~/.bash_profile is untracked and can make bash login shells skip ~/.profile$' "$err" "T19 bash_profile, though empty"
has '^dotfile drift: ~/.bash_login is untracked and can make' "$err" "T19 bash_login"
has '^dotfile drift: ~/.zlogin is an untracked shell startup file$' "$err" "T19 zlogin"
eq "$(printf '%s\n' "$err" | wc -l | tr -d ' ')" 3 "T19 those three only"
[ -e "$H/.bash_profile" ] && ok || bad "T19 left in place"
rm "$H/.bash_profile" "$H/.bash_login" "$H/.zlogin"
echo staged >> "$H/settings.json"; Y add settings.json; syncl; age; syncl
has 'settings.json differs from HEAD' "$err" "T19 a staged edit counts"
Y reset -q --hard HEAD

# T20: a link to a tracked file (a yadm alternate) is tracked; yadm unable to compare is said
ln -s settings.json "$H/.zprofile"; syncl; eq "$(cat "$D")" "" "T20 alternate link is no drift"; rm "$H/.zprofile"
mv "$H/.local/bin/yadm" "$W/yadm.real"
printf '#!/bin/sh\ncase "$*" in *"diff --name-only HEAD"*) exit 1 ;; esac\nexec "%s" "$@"\n' "$W/yadm.real" > "$H/.local/bin/yadm"; chmod +x "$H/.local/bin/yadm"
syncl; age; syncl; eq "$rc" 10 "T20 loud"
has '^dotfile drift: yadm could not compare' "$err" "T20 named"
mv "$W/yadm.real" "$H/.local/bin/yadm"

echo "$pass passed, $fail failed"; [ "$fail" -eq 0 ]
